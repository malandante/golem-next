# golem-next / Golem transport architecture

*Versión en español: [es/architecture.md](es/architecture.md).*

Status: design being implemented, updated 2026-10-03. This document describes
the NextZXOS/UART/I2S base already implemented. The product extension and the
generic API are in [golem-architecture.md](golem-architecture.md). The
hardware is still not validated.

## 1. Scope and flow

mt32-pi will run bare metal on an external Raspberry Pi 4. The Next's
Accelerator header will carry the UART and the I²S return through standard
GPIOs. The Golem v1 module will select Munt or FluidSynth with the mt32-pi
fork's versioned SysEx and get its confirmation through the same UART. No
NextPi/Linux, network server on the Pi, synthesis on the Z80 or integration
specific to any game is needed.

```mermaid
flowchart LR
  F[MIDI file] --> P[.MT32: parser and sequencer]
  P -->|M_DRVAPI| D[GOLEM.DRV]
  D <-->|two-way UART MIDI| M[Golem Pi 4 / mt32-pi]
  M --> E{Engine}
  E --> MT[Munt]
  E --> FS[FluidSynth]
  M -->|I2S Pi to Next| A[FPGA and Next audio]
```

## 2. Decision: a standard driver with its own API

Reference consulted: [NextZXOS and esxDOS APIs, 24-05-2023, v2.08](https://gitlab.com/thesmog358/tbblue/-/raw/master/docs/nextzxos/NextZXOS_and_esxDOS_APIs.pdf), pages 26, 35–36, 45 and 66; its examples are studied as documentation, without copying code.

Summary of the official restrictions: up to four general drivers; a 512-byte relocatable resident image and optional extra banks. There is an API entry and an optional interrupt. Channels/streams are an extra capability of the driver. The API is reached through M_DRVAPI, IDE_DRIVER or BASIC's DRIVER. M_DRVAPI ($92) takes C=ID, B=function and HL/DE=parameters; carry clear means success, carry set an error, A=0 driver absent. Buffers must lie from $4000 up. IDE_DRIVER inverts the carry convention. The driver runs with interrupts disabled, keeps the index and alternate registers, and cannot use esxDOS hooks or ordinary restarts.

| Option | Value for golem-next | Decision |
| --- | --- | --- |
| Standard driver + own API | An explicit contract for version, errors, binary blocks and resources | Primary interface. |
| Driver with streams | Convenient for channel-oriented BASIC clients; needs open, close and byte-by-byte semantics defined | A future extension of the same implementation. |
| Extending/modifying the OS | Would add maintenance and coupling without solving a current need | Do not modify NextZXOS; use its existing extension point. |

The choice is one of design: the API can express a partial write, capacity and failure without turning MIDI into text. The file parser and the clock are the client's responsibility. A future stream would delegate to the existing transport, without becoming another sequencer or changing the primary ABI. BASIC channels must not be confused with disk streaming.

## 3. Proposed layout

The structure is created in steps, only when there is an implementation or a
concrete test.

| Planned path | Contents / boundary |
| --- | --- |
| `src/driver/` | Entry, API dispatch, state, installation/relocation; builds GOLEM.DRV. |
| `src/transport/` | The Pi's UART, configuration, FIFO and errors; linked into the driver and the diagnostics. |
| `src/audio/` | Configuring/restoring the I²S receiver; no PCM processing on the Z80. |
| `src/dot/` | CLI, files, diagnostics, cancelling and clean-up; builds the MT32 command. |
| `src/midi/` | SMF parser, per-track state, merging and scheduler; owned by `.MT32`. |
| `include/` | Published ABI, constants and structure descriptions. |
| `config/` | Profiles documented per MT32-Pi version and core; no ROMs. |
| `tools/` | Generators of original fixtures and trace comparison. |
| `tests/unit/`, `tests/integration/`, `tests/hardware/` | Parser, ABI/transport cases and physical procedures. |
| `tests/fixtures/` | Small synthetic MIDI and the expected bytes/times. |

Current state (#13, #76): the `.GOLEM` code is in `src/dot/golem_cli.s`
(constants, entry, exit and errors) and in modules included from
`src/dot/golem/`, in this order: `cli.s`, `memory.s`, `reader.s`, `smf.s`,
`scheduler.s`, `events.s`, `golem_client.s`, `transport.s` and `data.s`. The
order of inclusion is part of the binary's layout. `src/midi/`,
`src/transport/` and `src/audio/` do not exist yet. The I²S configuration is
done by the driver (`$A2`, #6). Keywords are compared with `match_word`
against the `kw_*`/`text_*` table in `data.s`. `src/dot/golem.s`, `mt32.s` and
`gm.s` only set `CLI_ENGINE` (0, 1, 2) and include `golem_cli.s`: `.MT32` and
`.GM` ask a Golem for the engine before `play` and `note` (`select_engine` in
`golem_client.s`).
| `docs/` | Contracts, wiring, decisions and measured results. |
| `dist/` | Package generated for the SD card, created in M7. |

M2's start used SNasm 3.4.0.0, included with NextBuild 10; the diagnostics use
ZX Basic 1.18.7-nb9 and the host Python 3.13, included with NextBuild. CI and
the minimum supported versions will be fixed after the NextZXOS test.

## 4. GOLEM.DRV and the experimental API

The driver owns the UART/audio while a session is acquired. `.MT32` acquires at the start and releases through a single exit path. There will be no simultaneous clients at first. Conflicts with other Accelerator utilities will be documented: there is no automatic arbitration with programs that write the ports directly.

The experimental ABI 0.2 assigns functions 0–6 provisionally and the
development ID `$2D`; they are neither stable values nor an official
reservation. The exact contract is in [driver-api.md](driver-api.md).

| Operation | Proposed contract |
| --- | --- |
| QUERY | MT32-NEXT signature, major/minor version, capabilities and limits; without touching the hardware. |
| ACQUIRE | Refuse concurrent use; save the accessible state and apply the validated profile. |
| WRITE | Buffer and length; take a bounded prefix and return exactly how many bytes were taken. |
| STATUS | Local state, TX capacity and errors detected; does not amount to a confirmed presence of the Pi. |
| DRAIN_STATUS | Query TX progress without waiting inside the driver. |
| RELEASE | Close the session/restore the configuration where possible and leave a defined state. |
| READ | Take a prefix already available in RX, with a fixed limit and no waiting. |

WRITE keeps no client pointers after returning. If there is no room it returns zero progress/busy; the client keeps the pending part. It never sends the whole block again after a partial write. Buffers must be in memory visible during the call; check length, end and bank crossings before accepting them. In `M_DRVAPI`, dot commands give that pointer in `HL`, while standard/NEX programs give it in `IX`; NextZXOS normalises both and the driver gets it in `HL`.

The official table [DriverIDs.txt](https://gitlab.com/thesmog358/tbblue/-/blob/master/docs/nextzxos/DriverIDs.txt)
does not have a MIDI class yet and asks for new IDs to be requested from its
maintainer. That is why QUERY returns the signature `MT`, which lets a
collision be told apart during development, and the ID will not be frozen
until that coordination is done.

No IM1 of its own and no sequencing queue in the first version. Use the TX capacity available, a fixed limit per call and an immediate return; never wait for a SysEx to finish. In CSpect, 32 samples per path at 3.5/7/14/28 MHz and 50/60 Hz bounded a 16-byte `WRITE`; the worst bound seen per speed was <1.603/0.834/0.513/0.321 ms and, with the FIFO full, <1.154/0.385/0.193/0.193 ms. Repeat on hardware. The client does time-outs and retries. An empty FIFO must not be confused with the last bit already sent: check it for the chosen core before disconnecting/restoring the UART.

Initial budget: try to keep the entry and the minimal state in the resident part; measure the real size. If it does not fit, allocate a bank explicitly and document the cost, without assuming that the whole implementation will fit. Any MMU change must be undone. Configuration that cannot be read or restored needs an explicit policy and a documented final state.

## 5. Next ↔ Pi UART

Music protocol: standard MIDI bytes, with no golem-next header or added RPC.
For administration, the Golem fork of mt32-pi adds a versioned `$7D` SysEx
with a transaction and `ACCEPTED/READY/ERROR/STATUS` replies, described in
[mt32-pi-control.md](mt32-pi-control.md). The driver only moves those bytes
both ways; it does not know the protocol, and it does not turn an empty FIFO
into an ACK.

Initial profile to test: 31250 baud, 8N1, no RTS/CTS. In this profile each byte takes ten bits, about 320 microseconds: the theoretical maximum is 3125 bytes/s. The sequencer must recognise saturation and report delays; it must not drop bytes silently. Higher speeds will need a matching profile and measurements.

According to the [official ports.txt](https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA/-/raw/master/cores/zxnext/ports.txt), the UARTs share ports: $153B selects the Pi with bit 6, $133B transmits/reads status, $143B receives/sets the divisor and $163B sets the frame. The divisor depends on the system clock, not simply on the Z80 turbo. The revision consulted describes a 64-byte TX FIFO and a 512-byte RX one: check against the installed core.

The transport will keep the earlier selection where appropriate and will not
configure the ESP UART by accident. RX is optional for music and required only
for confirmed administrative operations. SysEx messages keep their order and
limits; the buffer's internal fragmentation adds no artificial F0/F7.

## 6. External cable and the I²S return

**Isolate 5V and 3V3 on every conductor between the two boards; power the Next and the Pi separately and join GND.** Do not use the Accelerator's supplies for the external Pi. A 3.3 V GPIO signal is not the same as the 3V3 supply line that is left disconnected.

Proposed logical map, with physical numbers of the Pi's standard 40-pin header only; **do not carry them over to the physical position on the Next without checking its schematic/orientation**:

| Signal | Pi BCM / physical pin | Proposed direction |
| --- | --- | --- |
| Pi UART RX | GPIO15 / 10 | Next TX → Pi RX |
| Pi UART TX, optional | GPIO14 / 8 | Pi TX → Next RX |
| PCM_CLK / BCLK | GPIO18 / 12 | Pi → Next |
| PCM_FS / LRCLK | GPIO19 / 35 | Pi → Next |
| PCM_DOUT | GPIO21 / 40 | Pi → Next, audio |
| PCM_DIN | GPIO20 / 38 | Not connected in this one-way proposal |
| Ground | GND, pin 6 for example | Common |
| 5V supply | Pins 2 and 4 | Isolated, do not connect |
| 3V3 supply | Pins 1 and 17 | Isolated, do not connect |

References: [Raspberry Pi hardware](https://www.raspberrypi.com/documentation/computers/raspberry-pi.html), [MT32-Pi GPIO MIDI input](https://github.com/dwhinham/mt32-pi/wiki/GPIO-MIDI-interface). UART/I²S are standard GPIO functions, not signals exclusive to a Pi Zero. This does not prove the electrical/timing compatibility of every model with the Next.

Before powering up: identify pin 1 and both sides of the connectors; check continuity signal by signal, the common GND and that no supply rails are connected. Use a short cable and check it is sound; record its length. Do not connect live, and do not leave signals driving a board that is off without studying protection against back-powering. It is not an RS-232 link or a direct MIDI DIN input.

The [official register list](https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA/-/raw/master/cores/zxnext/nextreg.txt) defines $A0 bit 5 for the UART and bit 4=1 for communication with the Pi. In $A2, bits 7:6=11 select stereo and bit 4=1 receives PCM_DOUT from the Pi. The reserved bits of the target revision must be respected, including the historical changes about the clock. Do not fix a register literal without checking the core.

Decision (#6): the driver's `ACQUIRE` saves NextReg `$A2`, writes `$D2`, and `RELEASE` restores it. `$D2` is the value validated on hardware with mt32-pi on 2026-10-05 (bits 7:6 and 4 as above; bit 1 stays as validated, still to be checked against the installed core's `nextreg.txt`).

Candidate configuration to **merge into the file of the installed version**, not a full replacement:

```ini
[midi]
gpio_baud_rate = 31250
gpio_thru = off

[audio]
output_device = i2s
sample_rate = 48000
```

The options were checked against [mt32-pi.cfg](https://github.com/dwhinham/mt32-pi/blob/main/sdcard/mt32-pi.cfg) and [I²S output](https://github.com/dwhinham/mt32-pi/wiki/I%C2%B2S-DACs). Select MT-32 synthesis and the GPIO input in the installed version, so that a USB device does not change the input. Keep the rest of the upstream profile's settings until measured.

M1 hypothesis: the Pi provides clock and data; the Next receives and mixes. Measure the BCLK/LRCLK frequency, word/slot width, polarity/alignment and channels; 48 kHz is a starting point, not a validated combination. The Next sends no audio to the Pi and needs no external DAC for this return. Record latency and distortion. If it fails, keep M1 open and review the configuration before going on.

## 7. `.MT32` and the player

The command coordinates files, memory, UI, clock, transport and a clean exit. The SMF reader is kept apart from the scheduler through normalised events: absolute time, track, original order, type, length and data or a reference to the payload. The driver only sees MIDI bytes ready to go.

Initial design for [SMF](https://midi.org/standard-midi-files-specification):

- Validate MThd/MTrk, sizes, file limits and VLQs. Support formats 0/1 with a positive PPQN. Refuse SMF 2 and SMPTE with a clear error.
- Initial tempo 500000 microseconds per quarter note; tempo changes from tempo events. Keep the remainder of `delta_ticks * tempo / PPQN`, with wide enough arithmetic and overflow detection.
- Cursor, absolute tick and running status independent per track. Sort by tick and break ties by track index and order in the file. Tempo changes affect the following interval; document how several in the same tick are resolved.
- Restore an explicit status when producing each channel message, so that merging tracks does not mix implicit states. Apply the SMF rules that cancel running status on meta/SysEx events, and test them.
- Note On/Off, pressure, Control Change, Program Change and Pitch Bend; exact lengths. Do not send meta events or SMF structural bytes to the cable.
- Tell apart F0, F7 continuation and SMF's F7 escape; keep the payload and avoid adding delimiters that do not exist. Keep the state of an open SysEx and detect truncation.

The first memory strategy is to load a file that fits in allocated banks and walk it with track cursors, avoiding SD reads at the moment of each event. M4 must measure and publish the maximum size, number of tracks and RAM use. Files that are too big are refused before playing. Streaming larger files would come later, with read-ahead and specific measurements.

The first implementation allocated four 8 KiB banks for the file and mapped
it whole at `$8000-$FFFF`, with a limit of 32767 bytes. Since 5 October 2026
(#14) the file is read whole into as many 8 KiB banks as it needs, asked for
one at a time from `IDE_BANK` (up to 128: 1048575 bytes). File positions are
24-bit and `src/dot/golem/reader.s` reads byte by byte: the bank that holds
the position is mapped in MMU 7 (`$E000-$FFFF`) only when it changes. At the
start of each event, and after each call to the driver, it is mapped again,
because a system call may have changed MMU 7. So the SD card is not read
during playback, at the cost of memory and loading time: a 646 KB MIDI file
takes 79 banks, plus the work bank. If there are not enough banks, `play`
fails with “not enough memory banks” and frees those it already had. MMU 4–7
are kept and restored, and 24 tracks are allowed.

Since #57, `play` runs entirely at 28 MHz (loading included) and the common
exit restores the caller's speed. At 3.5 MHz the byte-by-byte reader and the
16-byte driver calls could not keep the UART busy: KQ5's introduction (73
SysEx messages, 18584 bytes) went out at about 2500 bytes/s instead of 3125.
Also, the time the scheduler spends waiting for the UART (counted in raster
lines in `elapsed_lines`) was 16-bit and saturated at 4.2 s, and paying that
debt line by line went slower than real time at 3.5 MHz. Now the counter is
24-bit and validating a long SysEx counts lines every 16 bytes, so that no
whole frame goes by unseen. On the Next, KQ5's first note sounded 14.6 s
after loading instead of 7.2. In the harness with a UART limited to 3125
bytes/s, 73 SysEx messages of 254 bytes at tick 0 and a note at 7.2 s: the
note came out at 9.0 s before #14, at 10.2 s with #14 and now at 7.26 s, the
same as without SysEx. The

command is loaded below `$4000`. Since 4 October 2026 (#2), all the
subcommands also reserve a work bank of their own and map it in MMU 3 while
they run. It holds the I/O buffer, visible at `$6000`, and the local stack at
`$7FF0`. Before, both were in bank 5, where NextZXOS keeps the BASIC program
and its variables, which got corrupted. The command line is parsed before the
bank is mapped, because it may also be at `$6000-$7FFF`. On exit the caller's
stack comes back before MMU 3 is restored and the bank freed. These limits are
checked before acquiring the driver.

Since December 2026 `.GOLEM` is larger than 8K. NextZXOS loads only a dot
command's first 8K at `$2000` and leaves its file open just after them; the
rest is an overlay that the command reads itself (`M_GETHANDLE`, `F_READ`)
into the work bank at `$6400`, right after mapping it and before anything
else. The first 8K keep everything that runs before the bank is mapped (the
parse), after it is freed (the final message) or in `cleanup` (which also
runs when the overlay could not be read): the parser, memory, the Golem
client, transport and data. The overlay is the play engine: the reader, the
SMF parser, the scheduler and the event decoder. `check_golem_layout.py`
checks that the first part fits in 8K and the overlay lies between the track
states and the stack; `test_golem_set.py` runs the loader. With `channel`
added, the first part takes 5851 bytes of 8192 and the overlay 2542; with
the DX7 (`engine dx7`, `cartridge`), 5955; with the drums, 6006.

The scheduler accumulates microseconds with an exact remainder and watches
NextRegs `$1E/$1F`, the read-only raster counter. It reads NextReg `$05` at
the start and selects 50 or 60 Hz without depending on the interrupt handler
or taking a CTC. The musical unit is 1 ms: at 50 Hz it shares each frame's
312 lines among twenty steps of 15/16 lines; at 60 Hz it shares 786 lines of
three frames among fifty steps of 15/16 lines. Both sequences add up exactly
to their period and accumulate no integer drift. The mode is fixed when
playback starts; changing 50/60 Hz during a song is not supported. Keep the
events even when they arrive late, count delays and allow cancelling; do not
compress SysEx gaps automatically.

The first version quantised to the whole frame. In `MI_1.MID`, 1129 of 1546
positive intervals between notes under 20 ms collapsed to the same instant,
and listening revealed fluctuations. A later prototype tried to serve every
line (~64 µs), but at 3.5 MHz its own accounting exceeded that budget and
`TESTTIM.MID` ran about 5.38 times too slow. Both designs were dropped. The
1 ms step keeps the useful resolution without needing a full scheduler pass
per line.

As a software reference, `TESTTIM.MID` places events at 0.0, 0.5, 0.9 and
1.9 s and includes changes of 500000→400000→500000 µs per quarter note. The
1 ms step matrix passed at 3.5/7/14/28 MHz both at 50 and at 60 Hz with a
tolerance of ±50 ms. At 50 Hz the largest absolute error seen was 4 ms. At
60 Hz/3.5 MHz the TCP arrival showed up to 26 ms and split messages of the
same tick; repeats confirmed it is a reproducible limit of this bench, which
includes the scheduling of CSpect, the plugin, TCP and Windows. That figure is
not attributed to the UART nor presented as physical jitter: M4 requires a
capture on the real line.

Using the Next's CTC as a fine clock was evaluated: its base is independent
of the turbo, but the current core only exposes four channels, channel 3 can
feed the joystick clock, and a channel's configuration cannot be read back to
restore it. No CTC will be taken without an explicit reservation. The 50/60 Hz
raster prototype avoids that collision and stays as the current
implementation.

`.MT32 play` is a foreground validation player and can take the process for
the whole song. It is not the concurrent interface meant for a game. Before
M6 is frozen, a cooperative sequencer will be extracted: a `pump/update` call
with a bounded budget will process only the events due and return control at
once. The driver will stay limited to non-blocking transport and will not
take on a parser, a clock or an autonomous queue.

On end/cancel/error: resolve any partial message by a documented policy, send a MIDI clean-up where possible, wait outside the driver with a time-out, close files, free banks and the session, restore the state and return a useful error. Test exiting during a SysEx and a transport failure: the clean-up is best effort if it cannot be sent.

## 8. Fixtures, dumps and tests

Our own utilities will produce synthetic MIDI and a readable oracle of the expected bytes and times. Do not copy a parser or code from other projects. Keep small fixtures in the repository; commercial dumps, ROMs and private captures stay out.

| Level | Cases / evidence |
| --- | --- |
| Parser | Minimal SMF0; SMF1 with simultaneous events; variable tempo; running status per track; segmented F0/F7; unknown meta; End of Track. |
| Negative | Truncated header/chunk, length beyond the file, invalid VLQ, missing status, zero division/SMPTE, unsupported format, too many tracks/too much memory. |
| Scheduler | Simulated clock, tempo changes, fractional remainder, ties, overflow, dense events, lateness and cancelling. |
| Transport/API | Full FIFO, zero progress, partial acceptance and exact order; ID taken/absent; incompatible version; register/MMU preservation and release. |
| Hardware | Captured UART, stereo audio, cold start, no Pi, long SysEx and jitter measurement with fixed versions. |

The reproducible physical procedure, the probe topology, the CSV importer and
the evidence template are kept with the hardware tests. The logic analyser is
connected in parallel and the PC stays out of the functional Next↔Golem path.

Compare outputs with expectations written by hand for the minimal cases, besides any generator, so as not to validate the parser against itself. An emulator without the Pi's UART/I²S does not certify the physical path.

The local Monkey Island material is already identified: `MI_1.MID` is an
MT-32 SMF1 of 17 tracks, and its Quest Studios sheet says it uses the factory
timbres, without a patch bank. The collection keeps the `MI_*.MID` series for
the MT-32 apart from the General MIDI conversions; `MIGM1.TXT` says so
explicitly for the opening theme. So the absence of SysEx in `MI_1.MID` is
right, and M5 must check factory programs/timbres, complete playback and a
clean end, not demand a patch load that does not exist. `.SYX` still
describes messages without song timing, and a raw capture would need
timestamps; do not force `.MT32 play` to guess those formats.

## 9. Implementation status

The software diagnostics, `GOLEM.DRV`, `.MT32` and `.GOLEM` exist. The driver
installs and its ABI is exercised with separate clients under NextZXOS in
CSpect. The player has run SMF0/1 fixtures and real files; F0/F7 SysEx,
cancelling with clean-up, negative SMF cases and error reports are validated.
The call duration and state preservation are measured in CSpect, and the 1 ms
raster clock holds at 3.5/7/14/28 MHz and 50/60 Hz.

On 2026-10-05 the system sounded for the first time on real hardware with a
Pi 3: UART, I²S and the Next's mixing work. M1 stays open until there are
captures and measurements of clock and data; M4 also needs the timing
comparison and the jitter on hardware. The following sections describe the
design and the history of the bench.

## 10. Software integration bench with CSpect and Munt

CSpect is used as an integration bench before and alongside the physical tests. The aim is to run the same `GOLEM.DRV` and the same NextZXOS clients that will be used on the Next, watch the Accelerator's UART and hand the MIDI bytes to Munt on the host. This bench does not change the production architecture or introduce a new protocol on the Pi.

```text
.MT32 / test client on NextZXOS
              ↓ M_DRVAPI
           GOLEM.DRV
              ↓ Pi UART emulated by CSpect
      MT32NextUartBridge plugin
              ↓ local TCP 127.0.0.1:15320
 exact capture / WinMM–MIDI bridge
              ↓ Windows MIDI or libmt32emu
             Munt
              ↓
        host audio
```

The first test ruled out the virtual COM port route. A CSpect plugin of our
own was written that owns the Pi UART ports and exposes a two-way local TCP
stream. This avoids installing an old kernel driver and keeps the 8 bits of
MIDI and SysEx. Only one plugin may own those ports; the official
`UARTReplacement.dll` is disabled while this bench is used.

The host offers two receivers: a binary capture with automatic comparison and
a WinMM bridge to Munt. The parser supports channel messages, running status,
System Common/Realtime and SysEx without adding delimiters. Audible playback
is supporting evidence; the binary trace is the oracle. The bridge takes
`--sysex pass|drop` to compare the same sequence with and without System
Exclusive without changing the driver, the scheduler or the channel events.

This bench can test installation and ABI, selecting the Pi UART, partial writes, exact byte order, simulated saturation, the SMF parser and scheduler, SysEx, cancelling and clean-up. It does not certify the pinout, electrical levels, wiring, the effective physical pace at 31250 baud, the real FPGA's timing, I²S BCLK/LRCLK/data, the Next's mixing, audio latency or physical jitter. So it never closes M1 nor replaces its hardware captures.

On 2026-10-01, with CSpect 3.1.4.0 and Munt, the diagnostics produced exactly
`91 3C 64 81 3C 00` and audible sound. Then NextZXOS installed the driver and
the `MTTEST` client repeated the trace through `M_DRVAPI`; an `F8` marker after
`.uninstall` confirmed that the sequence went on. The plugin's deterministic
pressure validated partial writes and zero progress without changing the
order. Tests with separate clients covered absence, an ID taken and API
errors. The driver's duration/state matrices and `.MT32 note`/`status` are
covered in CSpect; validating the time source physically is still pending.
The first fixture avoided `PAUSE`, which in a NEX entered the ROM and blocked
the test; it uses raster crossings to advance 25 frames.

The same day, `.MT32 play TEST1.MID` merged two tracks and produced exactly
`C1 00 91 40 64 91 40 00`, followed by All Notes Off on the 16 channels. Then
it played `MI_1.MID` (SMF1, 17 tracks, 29608 bytes) through Munt without
adding the commercial file to the repository. Its sheet identifies it as an
MT-32 version based on factory timbres and without a patch bank; the zero
SysEx in the inventory are therefore expected. Listening confirms the
functional path; it does not replace the timing comparison or the physical
test.

A display SysEx split across SMF F0/F7 events was also captured exactly,
without leaking lengths or deltas to the cable. For cancelling, a three-note
organ chord was held for 10 seconds: SPACE produced All Notes Off on the 16
channels directly, before the planned Note Offs, and Munt cut the sound at
once.

On 2026-10-02, `TESTSAB.MID` gave an audible check: two identical organ notes
and a Roland DT1 that temporarily changes `Key Shift`; with the SysEx filter
both sounded the same, and with it sent the second went up an octave. As an
extra real case, a local King's Quest V soundtrack had 165 DT1 messages with
valid checksums. A local 30 s excerpt, within the initial memory limit, kept
74 SysEx messages and produced an unmistakable instrumental difference against
the same playback filtered. The 646786-byte original needs streaming to be
played whole and is not added to the repository.

The negative suite refuses format 2, SMPTE division, a truncated track length
and a five-byte VLQ before acquiring the driver. A following `TEST0.MID`
produces the suite's only trace, which shows the return and that the
transport is not contaminated. If an F0 is left open during playback, the
error exit sends F7 before All Notes Off; the case is validated with
`BADSYX.MID` and an exact byte comparison.
