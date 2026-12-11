# M6 phase 1: the GSEQ format and playback library

*Versión en español: [es/m6-gseq.md](es/m6-gseq.md).*

Proposal of 6 October 2026 for release 1.0 (#62, #15). Status: **approved on
6 October 2026** as the basis of the implementation; the open questions at the
end are still undecided, and details may be adjusted while implementing (any
change is noted here with its date).

**Name:** GSEQ stands for *Golem Sequence*, and the files have the extension
`.GSQ`. Decided on 6 October 2026: the format is Golem Retro's music standard
for the Next. The format and the library are MIT and work with any MIDI
synthesiser connected by the cable, not only with the Golem Sound Module.

M6 phase 1: play a sequence, loops, pause and resume, stop with a clean-up and
send direct events (sound effects), with bounded work per call and no waiting.
Phases 2 and 3 (interactive music in the style of iMUSE) reuse this format:
their records are reserved from now on so that phase 1 files stay valid.

It starts from an earlier player written for a game (times in 20 ms frames, a
single bank) and fixes its limits: times in milliseconds, more than one bank,
loops and room to grow.

## Starting decisions

- **Everything fixed is worked out on the PC.** The converter merges the
  tracks, turns ticks into milliseconds with the tempo map, validates the
  SysEx and writes each message with its status byte explicit. The Next only
  compares times and copies bytes.
- **The library does not acquire the driver.** The client does `ACQUIRE` and
  `RELEASE` of `GOLEM.DRV`; so it can keep it acquired for the whole game and
  share it with other uses, such as sound effects.
- **The client supplies the clock** (section “Clock”). The library installs
  no interrupts and does not read the raster.
- **At most one write to the driver per call,** of up to 16 bytes. No call
  waits.
- **MIT licence,** with no code derived from GPL projects.

## The GSEQ format (extension `.GSQ`)

All multi-byte integers are little-endian, except the VLQs.

### Header (32 bytes)

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | Signature `GSEQ` |
| 4 | 1 | Major version: 1. A library refuses major versions it does not know |
| 5 | 1 | Minor version: 0. Minor versions only add things that can be ignored |
| 6 | 2 | Header size in bytes (32). The data starts there |
| 8 | 2 | Flags: bit 0 = the sequence loops; the rest 0 |
| 10 | 2 | Mask of the channels used (bit n = MIDI channel n+1). Tells the game which channels are free for sound effects |
| 12 | 3 | Data length in bytes (up to 16 MB) |
| 15 | 1 | Target profile: 0 any, 1 MT-32 / CM-32L, 2 General MIDI. For information: the library does not change because of it; it lets the game choose the version of the music for the active engine (added on 2026-10-06, `--target`) |
| 16 | 4 | Length in ms (the time of the end record) |
| 20 | 3 | Loop offset within the data: the record after the loop start (order `$02`); 0 if none |
| 23 | 1 | Reserved, 0 |
| 24 | 4 | Time of the loop start in ms (that of the `$02` record); the delta of the record at the loop offset counts from here |
| 28 | 2 | Checksum: 16-bit sum of all the data bytes |
| 30 | 2 | Reserved, 0 |

### Records

Each record is a **delta** and a **type**, followed by its contents:

- **Delta:** milliseconds since the previous record, as a VLQ (1 to 4 bytes,
  as in SMF; at most 2^28−1 ms). The first counts from the start.
- **Type `$80`–`$EF`: channel message** with its status byte explicit,
  followed by 1 data byte (`$Cx`, `$Dx`) or 2 (the rest). 7-bit data. No
  running status in the file.
- **Type `$F0`: SysEx.** A VLQ length and then the bytes that follow `$F0`,
  the last one always `$F7`. All the bytes in between are 7-bit. Up to 65535
  bytes. The converter has already validated it; the library checks the
  length and limits again before sending the first byte.
- **Type `$FF`: control.** An order byte, the length of the parameters as a
  VLQ, and the parameters. An unknown order is skipped whole thanks to the
  length, so minor versions can add orders.
- Any other type (`$00`–`$7F`, `$F1`–`$FE`) is a format error.

### Control orders

| Order | Phase | Meaning |
| --- | --- | --- |
| `$00` | 1 | **End.** No parameters. If the header marks a loop, playback goes on at the loop offset and the sequence clock goes back to the loop start time; otherwise the sequence ends |
| `$01` | 1 | **Notice** for the game: one byte with a number. The library leaves it in a variable the client can read (see the API); it does nothing else |
| `$02` | 1 | **Loop start.** No parameters. Marks the point to go back to; playing it does nothing. The converter writes it when there is a loop (added on 2026-10-06 while writing the converter) |
| `$03` | 2 | **Label** (GSEQ 1.1): the target of jumps; one byte with its index |
| `$04` | 2 | **Label table** (GSEQ 1.1), the first record: the count and, per label, its position (3) and time (4) |
| `$10`–`$1F` | 2 | Reserved: iMUSE marks and triggers (`$10` mark: `docs/m6-interactive.md`) |
| `$20`–`$2F` | 2 | Hooks (`$20` jump, `$22` layer, `$23` part volume; the rest reserved): `docs/m6-interactive.md` |
| `$30`–`$3F` | 2–3 | Reserved: assignment and state of parts |
| `$40`–`$4F` | 3 | Reserved: speed, fades, snapshots for scanning |
| `$70`–`$7F` | — | Free for the client; the library ignores them |

Phase 1 treats everything other than `$00` and `$01` (including `$02`) as
“skip and do nothing”.

### What the converter guarantees

- Records are in time order, and ties keep the order of the source (lower
  track first, as `.MT32 play`).
- It always ends with an end record.
- In a loop, no note is left sounding when the end is reached, unless asked
  for explicitly; if any are, the converter warns.
- SysEx messages are whole and validated.
- Optional: a **gap after SysEx** (`--sysex-gap N` ms, from when it has left
  the cable at 3125 bytes/s). A real MT-32 needs it (ScummVM uses 20–70 ms);
  with mt32-pi it is usually not needed. If the next event falls earlier, the
  converter delays it and warns: it is a change in real time and must be
  visible.
- It warns if at some point the music asks for more than 3125 bytes/s,
  because on the Next it would arrive late.

## Converter (`tools/host/gseq.py`)

- Implemented in `tools/host/gseq.py` (2026-10-06), with tests in
  `tests/host/test_gseq.py` and a decoder that checks the file as the library
  will. Usage: `python tools/host/gseq.py music.mid -o MUSIC.GSQ
  [--loop | --loop-start-ms N] [--sysex-gap N] [--report report.json]`.
- A SysEx split into F0 + F7 packets within a track is joined into one and
  sent at the time of the first packet, with a warning. Lone F7 escapes are
  not accepted in v1.
- Phase 1 input: SMF 0/1 with PPQN. Ticks are turned into absolute ms with
  the tempo map and exact arithmetic (fractions), rounded to the nearest ms
  and written as deltas, so the error does not accumulate.
- Loops: by options (`--loop-start-ms`, or “from the start”) or by SMF marker
  events with the text `loopStart` and `loopEnd`.
- Output: the `.GSQ` and a report (bytes, length, channels, warnings about
  data rate and notes left hanging in the loop).
- It also takes a list of messages with their times (JSON), which is what
  game music extractors produce. So the packer is shared, and each extractor
  only has to understand its source format.
- Tests in `tests/host/` with synthetic fixtures, like the other tools.

## The library on the Next (`src/lib/gseq.s`)

### Memory

- **Sequence:** in 8 KB banks whose numbers the client gives in a table. The
  library reads through an MMU slot the client chooses (`$50`–`$57`) and
  restores it before returning from each call.
- **State:** about 150 bytes inside the library itself (the client includes
  it wherever it likes) and a 16-byte output buffer the client provides,
  visible to the driver (above `$4000`). The direct message is kept in the
  library and copied to that buffer when sent.
- **Keys down, for resuming (optional):** 2048 bytes (16 channels × 128
  notes, the velocity of each). If the client gives no buffer, resuming does
  not strike again the notes that were sounding.

### Clock

Each call takes in `DE` the current time in milliseconds, a 16-bit counter
that wraps. The library only uses differences modulo 65536, so it is enough to
call it at least once every 30 s; inside, it keeps the sequence time in
32 bits.

For those without a clock of their own, the library has an optional routine
that is called once per frame (from the interrupt, for example) and adds the
real length of the frame in ms with 8 bits of fraction. The length is
measured at start-up by counting lines, as `.MT32 play` does since #50
(20.26 ms at 50 Hz and 17.20 ms at 60 Hz on the Next measured). With that
clock the resolution is one frame. A finer one, interpolating with the
raster, is left for later if needed.

### Calls

The same convention as the driver: input registers, carry set and the code
in `A` on error. It does not use `IY` (the ROM needs it in interrupts) and
keeps `IX`.

| Routine | Input | Effect |
| --- | --- | --- |
| `gs_init` | `HL` = 16-byte output buffer, `A` = MMU register to read through (`$50`–`$57`), `DE` = key table (2048 bytes) or 0 | Prepares the state |
| `gs_open` | `HL` = bank table (number of banks and list) | Checks the header, version, lengths and checksum; stays stopped at the start |
| `gs_start` | `DE` = now | Cleans the synthesiser (as a stop does) and starts playing from the start; the song time starts once the clean-up has gone out |
| `gs_pump` | `DE` = now, `B` = budget | Sends what is due, in up to `B` writes of 16 bytes (0 counts as 1; several short channel messages go together if they fit). It makes another write only if the driver took all the bytes of the previous one and something is left to send, so with little music it costs the same whatever the budget. It never waits. Returns the state in `A` |
| `gs_pause` | `DE` = now | Freezes time, finishes the message half sent and then sends CC7=0, CC123=0 and CC120=0 on the 16 channels, over the next calls to `gs_pump` |
| `gs_resume` | `DE` = now | Moves the origin by the length of the pause, gives each channel back its last CC7 (100 if the music did not set it) and, if there is a buffer, strikes again the notes that were sounding |
| `gs_stop` | — | Finishes the message half sent (a SysEx begun is completed) and sends CC64=0, CC123=0, CC120=0 and CC7=100 per channel over the next calls; when done it is “stopped” |
| `gs_send` | `HL` = message, `B` = length (≤16) | Direct event (sound effect). It goes out on the next call, before the music due, but never inside a SysEx of the music. Carry if the direct buffer is busy |
| `gs_send_long` | `HL` = message, `DE` = length (0 only asks) | A message of any length (a Golem frame, a long SysEx). It starts when the music that was due has gone (never inside a SysEx of the music) and, once started, goes before everything else until its end: it is never mixed with anything. It is read from `HL` while it goes out: do not change it or put it in the MMU slot given to `gs_init` until it has gone. Carry while the previous one has not gone. It is the sender `gp_set_sender` takes (`sound-params.md` 10.5). In the loadable bank it is entry 11 (minor version 1) |
| `gs_query` | — | `A` = state and `HL` = a block with the state, error code, last notice (order `$01`), loop count (16 bits), sequence time in ms (32 bits) and target profile. Z set if nothing is left to send (no bytes, no SysEx half sent, no clean-up, no direct message) |

States: stopped, playing, paused, stopping (clean-up in progress), ended and
error. A malformed record on the Next leads to “error”: the message going out
is completed, the same clean-up as a stop is done, and the code is reported.

### Cost per call

Measured on 6 October 2026 in the Z80 harness (exact CPU T-states, without the
call to the driver, which the harness emulates), with a 110 KB stress GSEQ:
31 321 short messages in bursts of 1 to 8 per millisecond, 300-byte SysEx
messages, 640 sustained keys and a pause with resume. The driver is measured
separately with its own harness: a 16-byte WRITE costs 1780 T.

| Case | Before | Now |
|---|---|---|
| `gs_pump` with nothing to send | ~700–1000 T | the same |
| `gs_pump` filling 16 bytes with short messages (usual with dense music) | ~16 000 T | ~13 500 T |
| `gs_pump`, worst case seen | 30 423 T | 17 120 T |
| Reading a delta (`gs_read_delta`) | ~1300 T | ~200 T (1 byte) |
| Copying 16 bytes of SysEx | ~12 000 T | ~8100 T |
| A pause, stop or resume step | up to 10 649 T | the same |

Worst case with the driver: about 19 000 T, 3.4 % of a 50 Hz frame at
28 MHz (560 000 T) and 27 % at 3.5 MHz.

The two improvements: bytes are read from a stretch already mapped (up to the
end of the bank or of the data) without checking the end or working out the
bank at every byte, and a one-byte delta is kept as it is instead of shifting
32 bits seven times. The bytes sent are identical, and the times differ by at
most 1 ms in every test.

**Rate and budget** (decided on 6 October 2026): with one 16-byte write per
call, a game that calls once per frame sends 800 bytes/s, a quarter of the
cable (3125 bytes/s). That is plenty for normal music (KQ5 averages 109
bytes/s), but bursts take longer: KQ5's opening burst (18.5 KB of SysEx)
would take 23 s instead of 6. That is why `gs_pump` takes in `B` how many
writes it may make. Measured in the harness with a client that calls once
every 20 ms:

| File | Budget 1 | Budget 4 | Cable (client in a loop) |
|---|---|---|---|
| 75 KB of SysEx | 93.9 s | 24.8 s | 24.1 s |
| 110 KB stress, 20.5 s of music | 103.6 s | 26.2 s | 25.6 s |
| Worst call (without the driver) | 16 048 T | 59 832 T | — |

With budget 4 and the four driver writes (4 × 1780 T), the worst case is
about 67 000 T, 12 % of a frame at 28 MHz; it only happens while there is a
burst to send. A game with little margin passes 1 (and calls more often if it
needs to); one with margin passes 4 and needs only one call per frame. The
`.GSQ` client calls in a loop and passes 1.

## Clients and tests

1. **Our own test client:** a dot command (for example `.GSQ file`) that
   loads the `.GSQ` into banks as `.MT32 play` does, keeps the frame clock and
   calls `gs_pump` in a loop, with P to pause and S to stop. It is M6's second
   client and a tool for the hardware.
2. **A game in ZX Basic:** replaces its player with the library, with a ZX
   Basic binding (assembler routines included from a `.bas`).
3. **Harness:** compare the output bytes and times with those the converter
   computes, also with the UART limited to 3125 bytes/s, pauses, stops in the
   middle of a SysEx, and loops.

## Implementation (6 October 2026)

- **Library:** `src/lib/gseq.s`. The states are `GS_STOPPED`, `GS_PLAYING`,
  `GS_PAUSED`, `GS_ENDED` and `GS_ERROR`; the error codes, `GS_ERR_*`. On each
  call to `gs_pump`, in order: retry the bytes the driver did not take, go on
  with a SysEx half sent, the direct message, the pause, stop or resume
  clean-up, and finally the music due (up to 8 records or 16 bytes). Pause:
  CC7=0, CC123=0 and CC120=0 for one channel per call (9 bytes). The MT-32 is
  from 1987 and does not know All Sound Off (CC120): on the Next with mt32-pi,
  on 2026-10-06, a pause with CC120 alone left the notes sounding. Volume 0
  silences them at once and CC123 releases them; CC120 is kept for synths
  that do understand it. Resuming gives back the CC7 each channel had (the
  library notes it when sending it; 100 if it was not set), 5 channels per
  call. Stop: 12 bytes (CC64=0, CC123=0, CC120=0 and CC7=100, the power-on
  volume) for one channel per call. The same clean-up goes before every song:
  mt32-pi has its own power supply and keeps the notes of a session cut short
  (on 2026-10-06, switching the Next off in the middle of a note made that
  note sound again when KQ5 was loaded in the next session) or the channels at
  volume 0 after a pause and a stop. It is 192 bytes, about 60 ms on the
  cable; the song clock does not run while they are sent, and the first note
  may come out up to ~20 ms late while the FIFO empties. Resume: goes through
  64 entries of the key table per call and strikes up to 5 again.
- **Client `.GSQ file`:** `src/dot/gsq.s`, in `build-test-client.ps1`. Loads
  the file into banks, runs at 28 MHz and keeps a ms clock with the raster
  (lines of 224 or 228 T depending on the number of lines per frame). P
  pauses and resumes; SPACE stops. 4271 bytes with the library included. The
  loading dots are printed with the caller's MMU4, not with a bank of the
  file.
- **Z80 harness** (UART limited to 3125 bytes/s, time according to the CPU
  speed): `TEST1`, `TESTSYX`, `TESTSAB`, `TESTSPL` and `TESTTIM` converted
  give exactly the decoder's bytes plus the clean-up, with a time error of
  0–4 ms; a 75 KB GSEQ with SysEx messages of up to 9000 bytes gives its exact
  74545 bytes, at the pace of the cable. A 1000 ms loop repeats exactly until
  SPACE is pressed. Pause in the middle of a note: CC120 on the 16 channels,
  silence, and on resuming the note is struck again and released at its
  musical time. Stopping in the middle of a SysEx completes it (`F7`) before
  the clean-up. A file with a bad checksum is refused when opened; an invalid
  record with a correct checksum stops with a clean-up and the error report.
  No bank leaks, with MMU 3–7, IY and BASIC's memory intact.
- **A whole game on the Next (6 October 2026):** integrated with the library
  in a bank mapped in slot 2, the songs read through slot 1 and the sound
  effects through `gs_send` with their channels kept out of the clean-ups. On
  the Next with mt32-pi: the pause silences with no stuck notes and resumes
  with the volume, song changes and sound effects work. This validates the ZX
  Basic binding on hardware. The cost per call is measured (see “Cost per
  call”).

## ZX Basic binding (6 October 2026)

ZX Basic (Boriel, NextBuild's compiler) cannot include `gseq.s` directly: its
assembler does not have the SNasm/sjasmplus syntax. And a big game has very
little fixed memory free. That is why the library is also distributed as a
**loadable 8 KB bank**, and the binding is a small `.bas` that maps it, calls
it and unmaps it.

- **Bank:** `src/lib/gseq_bank.s`, with one file per slot address
  (`gseq_4000.s` … `gseq_e000.s`) because the code is not relocatable;
  `tools/build-gseq-bank.ps1` makes `GSEQ4000.BIN` … `GSEQE000.BIN`. It takes
  5179 bytes and includes the output buffer, a copy of the bank table and the
  key table, so the program only supplies the bank. It starts with a jump
  table (entry × 3: init, open, start, pump, pause, resume, stop, send,
  query) and carries “GSEQ”, 1, 0 at offset 27. It also serves C or any
  language that can map a bank and `CALL` it.
- **Binding:** `src/lib/gseq.bas` (MIT). `GsSetLibrary(bank, slot NextReg)`,
  `GsInit(data window NextReg, keys, channels)` (checks the signature),
  `GsOpen()` with the table in `gsBankTable`, `GsStart`, `GsPump(now,
  budget)`, `GsPause`, `GsResume`, `GsStop`, `GsSend(address, length)` and
  `GsQuery()` (copies the information block to `gsInfo` and sets `gsBusy`).
  They return the state, or 255 with the code in `gsError`; a record error
  during playback leaves the state `GS_ERROR` and the code in `gsInfo(1)`.
- **Memory rules:** each call maps the bank in its slot and then puts back
  what was there. Each bank entry puts the ROM in MMU0/1 for the call (as
  GOLEM.DRV requires) and then leaves whatever was there, and `gs_pump` puts
  the data window back to its contents before each WRITE. So the calling code
  may be paged in slot 1, and the window may be slot 0 or 1. Neither the
  stack, the interrupt routine, the bank table nor the message of `GsSend`
  may be in MMU0/1, in the bank's slot or in the data window. `GS_MAX_BANKS`
  (224 by default) limits the bank table for those short of fixed memory.
- **Clean-up channels** (6 October 2026): `gs_set_channels` (in the bank,
  `HL` of init; in the binding, the third parameter of `GsInit`, 0 = all)
  says which channels the start, pause, resume and stop clean-ups may touch.
  A game can keep channels for its sound effects, sent with `gs_send`; if the
  music's pause set their CC7 to 0, it would silence the effects too. In the
  harness, with channels 4 and 5 left out, the start, end and pause clean-ups
  skip them (126 bytes instead of 144) and resuming does not restore their
  volume.
- **Sequences in the middle of a bank** (6 October 2026): `gs_open` takes in
  `DE` where the sequence starts within the first bank (0–8191), and
  `GsOpen(offset)` passes it. Several short sequences, or a sequence and
  other data (a palette in front, for example), can share banks.
- **IX:** NextZXOS takes the buffer from `HL` in a dot command and from `IX`
  in a program. `gs_pump` now sets both before the WRITE; the binding keeps
  ZX Basic's `IX`.
- **Harness test:** `tests/zxbasic/gseq_test.bas` compiled with ZX Basic
  1.18.7 as a dot command, with the bank and the file preloaded, the driver
  reading the buffer from `IX` and a ms clock. TEST1, TESTSYX, TESTSPL and a
  75 KB GSEQ in 10 banks give exactly the expected bytes; the stress file
  with a pause at 3 s, resume at 4 s and a `GsSend` at 6 s gives silence from
  3.07 to 4.00 s and the effect at 6.03 s. A file with a bad checksum gives
  `GS_ERR_CHECKSUM` on opening, an invalid record leaves `GS_ERROR` with
  `GS_ERR_RECORD` in `gsInfo(1)`, and a bank without the signature gives
  `GS_ERR_LIBRARY` (7, the binding's own) without calling anything.
- **A game's layout in the harness:** the harness also models MMU0–2 and
  makes the driver fail if there is no ROM in MMU0/1. The test program
  compiled at $8000, with the stack in slot 3, the library in slot 2
  (`GSEQ4000.BIN`), the window in slot 1 and the sequence 1024 bytes into its
  bank gives the exact bytes of TEST1 and of the 75 KB GSEQ, with no driver
  call without the ROM; with the earlier library the same case fails with
  `GS_ERR_DRIVER`, which is what the test must catch.

## Open questions

- **Several sequences at once** (music and jingles): one only in phase 1.
  Sound effects go through `gs_send`. iMUSE phase 3 brings several players.
