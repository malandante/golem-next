# golem-next release notes

## 1.5.0 — 24 December 2026

Use it with the Golem firmware golem-1.5.0
(https://github.com/malandante/mt32-pi/releases). The Golem now has six
engines and can play several at once, one per MIDI channel; the Next can see
and change where the Pi sends the sound, and how hard it is working.
Everything from 1.4.0 works as before with either firmware; the new
commands need golem-1.5.0.

### Upgrading

- **The Pi's card:** take the firmware's new `kernel8-rpi4.img` and, if you
  keep your old `config.txt`, change three lines in its `[pi4]` section:
  `arm_freq=1500`, `arm_freq_min=600` and `over_voltage=0`
  (`over_voltage_min=-16` stays). With the old lines the Pi stays at
  600 MHz all the time, as before.
- Copy the whole `dot` folder: `.golem`, `.mt32`, `.gm` and `.opl3` changed.
  The driver (`GOLEM.DRV`) is the same as in 1.4.0. Programs that include the
  GSEQ library can be rebuilt to switch songs faster; nothing else changes
  for them.

### New

- **Three more engines** (firmware golem-1.5.0): MiniSynth, a virtual
  analogue synthesiser with its own patches (`.golem engine minisynth`,
  `.golem patch`); a DX7 in FM (`.golem engine dx7`, `.golem cartridge`,
  with your own 32-voice `.syx` cartridges in the Pi's `dx7` folder); and a
  drum machine (`.golem engine drums`), with the Golem's own analogue-style
  kit and your own kits of WAV files. `docs/engines.md` (in Spanish
  `docs/motores.md`) is a manual of the six. *[MiniSynth and the drum
  machine checked on hardware; the DX7 with its initial voice only, no
  cartridge]*
- **The mixer: several engines at once.** `.golem channel 10 drums` plays
  channel 10 on the drum machine while the rest follow the active engine;
  any channel to any engine, kept with `.golem save`. *[checked on hardware:
  MT-32, FluidSynth and MiniSynth together, a channel at a time]*
- **`.golem audio next|jack|hdmi`:** chooses from the Next where the Pi sends
  the sound (the Next, the Pi's headphone jack or the Pi's HDMI, the last two
  with the Next's own sound mixed in). The Pi restarts to apply it, in about
  ten seconds, and keeps it; no more taking its card out. *[checked on
  hardware]*
- **`.golem status` shows two more lines:** where the sound goes, and how hard
  the Pi works: `Golem: CPU 1500 MHz; load 23% (peak 61%); 52 C; gaps 0`
  (clock, the time spent making the sound now and the highest since the
  last status, temperature, and the times the sound ran dry). *[checked on
  hardware]*
- **The Pi 4 at its own speed when the music needs it** (firmware
  golem-1.5.0): it runs at 600 MHz and goes up to 1500 MHz when the sound
  takes half of its time, then back after five quiet seconds. *[checked on
  hardware]*
- **Talking to the Golem without the driver:** `docs/programming.md`,
  section 4: the five settings, the code in assembler and a NextBASIC test
  that plays a note. *[the NextBASIC test checked on hardware]*

### Changed

- `.GOLEM` is larger than the 8K a dot command gets: it reads its second part
  from its own file when it starts. Nothing changes in its use; the memory of
  a BASIC program is left alone. *[checked on hardware]*
- GSEQ switches songs faster (checksum eight bytes a loop, the key table
  cleared only when a note was played).

### Fixed (firmware golem-1.5.0)

- MiniSynth: high notes no longer buzz with aliasing, a stolen voice no longer
  clicks, and chords of pulse waves no longer go silent from the seventh note
  (a DC offset that the filter kept).
- MiniSynth: a General MIDI song's volume (CC 7) is each channel's volume, as
  on the other engines; it used to set the patch's volume and played 13 to
  20 dB louder.

### Known issues

- The Pi's headphone jack is for testing: several high notes together come
  out slightly out of tune and crackle there (a limit of its output). The
  Next and the Pi's HDMI are clean.
- Through the Next's HDMI, a long high note held on a pure tone can carry a
  faint, regular click, about two a second: the Next's HDMI clock and the
  Pi's differ by about 50 parts per million. The Next's own headphone jack
  and the Pi's HDMI are clean.
- The firmware hung once while three engines played together (MT-32, OPL3
  and FluidSynth on a Monkey Island song); it could not be repeated. If the
  Golem stops answering and one sound keeps looping, switch the Pi off and on.
- Not yet checked on hardware: DX7 cartridges and drum kits of your own.

### Documentation

- `docs/engines.md` / `docs/motores.md`: the six engines, their commands,
  controllers and files.
- Quick start: the Golem Link kit, and the three plastic supports for a Next
  without a Pi Zero (a minijack covers the fourth hole).

### Tested

On a ZX Spectrum Next (KS2) with a Raspberry Pi 4 and test builds of the
Golem firmware golem-1.5.0, 21 to 24 December 2026, through the Next and the
Pi's HDMI: MiniSynth (tuning, sixteen-voice chords, level against
FluidSynth), the mixer with three engines, the CPU speed and readings, the
drum machine, the DX7's initial voice, `.golem audio` and its persistence,
`.GOLEM` with every player and from BASIC, and the NextBASIC example without
the driver.

## 1.4.0 — 11 December 2026

Use it with the Golem firmware golem-1.4.0
(https://github.com/malandante/mt32-pi/releases), whose card needs no
editing (`output_device = i2s` is now its default) and comes with the
GeneralUser GS SoundFont again (golem-1.2.0 and golem-1.3.0 shipped without
it). Everything from 1.3.0 works as before with either firmware; Active
Sensing and the headphone jack need golem-1.4.0.

### Upgrading

- **If you keep your old `mt32-pi.cfg`:** in `[golem]`, change
  `loudness = off` to `loudness = auto` (the new default: on with the Pi's
  headphone jack, off with the Next or HDMI). A `golem.cfg` written by
  `.golem save` also keeps a `loudness` line, and it wins over
  `mt32-pi.cfg`.
- Copy the whole `dot` folder: every dot but `.gparam` changed. The driver
  (`GOLEM.DRV`) is the same as in 1.3.0. Programs that include the GSEQ
  library (`lib/gseq.s` or the `GSEQ*.BIN` banks) or `lib/midiin.s` should be
  rebuilt with these.

### New

- **All the Next's sound through the Golem,** for a VGA monitor or a monitor
  without speakers: the Next sends its own sound (beeper, AY, DAC/Specdrum) to
  the Pi, which plays it with the music out of its headphone jack or its HDMI.
  Needs one more line in the cable (GPIO20, pin 38), `next_input = on` in the
  Pi's `mt32-pi.cfg` and `.golem output golem` in the Next's autoexec. See
  the user guide, «Connection». *[checked on hardware with the Pi's
  headphone jack; HDMI not yet]*
- **A better headphone jack on the Pi:** oversampling, dither and noise
  shaping (firmware golem-1.4.0). Compared by ear on a Pi 4: the plain
  conversion crackles and sounds metallic; only oversampling with shaped
  dither (the default) is free of crackle. Pauses stay silent, also after a
  reverb tail. *[checked on hardware]*
- **A game reset no longer leaves a note hanging:** the GSEQ library and
  `.golem play` send Active Sensing (`FE`) after 250 ms without other bytes
  while music plays. If the Next stops sending (F4 in the middle of a song),
  the Golem cuts the notes still held 330 ms later; when only the sustain
  pedal is down it lifts it, so a song that ends normally keeps its last
  notes' fade (firmware golem-1.4.0). Games using the GSEQ library get it by
  rebuilding with this version. *[checked on hardware]*
- **Interactive music (GSEQ 1.1):** the composer marks jumps, labels, marks
  and layers in the MIDI file; the game arms hooks, jumps at a mark, fades
  parts and mutes layers while the music plays, with iMUSE semantics
  (`docs/m6-interactive.md`). New GSEQ calls `GsArm`,
  `GsJumpAtMark`, `GsLayer`, `GsFade`, `GsGoto` (library minor 2); demo
  `midi/INTERACT.GSQ` (`.gsq INTERACT.GSQ`, keys 1/2/3, T, D).
  *[checked on hardware]*
- **Golem detection for programs:** `lib/golemdet.s` (assembler),
  `golemdet.bas` (ZX Basic) and `lib/z88dk/` (C): no driver, no answer, a
  Golem (with its engines), an external synth or the driver busy, so a game
  chooses between its MIDI and its AY music (`docs/programming.md`, 1.1).
  *[the ZX Basic example `golemchk.bas` checked on hardware, with the Pi on
  and off; assembler and C in the simulator]*
- **MT32ED, the MT-32 editor** (`apps/MT32ED.NEX`): edits the Golem's MT-32
  on the Next while you hear it, for preparing a game song's set-up: parts,
  timbres and their partials, rhythm, system and the ROM set, a timbre
  browser, values typed or changed with the keys, the mouse or the wheel,
  partials copied and swapped, a tracker keyboard, an on-screen piano and a
  MIDI keyboard on the Pi playing the part being edited. Saves the set-up as
  `.SYX` and as `.MID` with the SysEx at the start; loads `.SYX`. It switches
  the Golem to the MT-32 engine when it starts. User guide, section 5.
  *[checked on hardware]*
- **The Golem Link** in the guides: fitting the two boards and the cable
  (quick start, Part 1 A).
- **Demo:** `midi/SUGARPLM.MID`, the *Dance of the Sugar-Plum Fairy*,
  sequenced by Javier Aguilar (General MIDI).

### Changed

- `.golem note` without a channel plays on channel 2 when the MT-32 engine is
  on (an MT-32 does not play channel 1), and on channel 1 otherwise.
- GSEQ jumps are lighter on the MIDI cable: a jump releases only the sustain
  pedals that are down, not one on every channel of the song. In the
  interactive demo every pulse note now leaves the cable within 1 ms of its
  time (it was up to 20 ms late at the loop, which could be heard).
- The `golemchk.bas` example waits for a key before ending, so its answer
  can be read when it is run from the Browser.

### Fixed

- **Reading MIDI from a program or a NEX:** `lib/midiin.s` (and
  `midiin.bas`, which includes it) gave the driver's `READ` its buffer only
  in HL. NextZXOS hands a program's or a NEX's call to the driver with the
  buffer in IX, so outside dot commands nothing was read: `MiGet` never got
  a message. Dot commands such as `.midimon` were not affected.
  *[checked on hardware with a USB keyboard on the Pi]*
- No whine or crackle over the Next's sound in the VGA setup: the link from
  the Next runs at 32 kHz (firmware golem-1.4.0, `next_input_rate`).
  *[checked on hardware, 19 November 2026, Golem Link v0.1]*
- No click when a game or `play` resets the MT-32 while a reverb tail is
  still sounding, or when the OPL3 engine stops a song or changes bank
  (firmware golem-1.4.0: a 5 ms fade around the cut). *[checked on hardware]*

### Known issues

- The Pi 4's headphone jack hisses: much less than before, and the music
  covers it, but next to soft notes it is loud. With the Next's or the Pi's
  HDMI there is no hiss.
- `.gsq` keeps time with the Next's raster: it can drift by about a second
  an hour against an external clock. Not heard in a game; it matters only
  when playing along with other equipment.
- After `.golem note` (or `.gm note`, `.mt32 note`) the note's tail and
  reverb go on sounding once the command has returned: the Golem plays what
  it was sent, the command does not wait for the tail.

### Documentation

- **Quick start** (`docs/quickstart.md`, in Spanish `docs/inicio-rapido.md`):
  the card needs no editing from golem-1.4.0; the demo.
- User guide: the VGA setup; `.golem save` keeps what `.golem` selects;
  Active Sensing in `docs/programming.md` (3.3).

### Tested

On a ZX Spectrum Next with a Raspberry Pi 4 and the Golem firmware
golem-1.4.0 (its test build), 10 and 11 December 2026: playing as before
with the Next's HDMI; the headphone jack and its settings compared by ear;
all the Next's sound through the Pi; Active Sensing with F4; the interactive
demo against a metronome; detection with the Pi on and off; a USB keyboard
read from a program; MT32ED from start to finish (values, partials, timbre
browser, `.SYX` and `.MID` saved and loaded, ROM set, a USB keyboard,
quitting).

## 1.3.0 — 9 November 2026

Use it with the Golem firmware golem-1.3.0 (https://github.com/malandante/mt32-pi/releases):
`.gparam` and the `gp_*` library need it, and an older firmware answers
"no answer" to them. Everything from 1.2.0 works as before with either
firmware.

### New

- **Sound parameters from the Next** (`docs/sound-params.md`): one
  protocol to read and change what the Golem plays, for games, editors and
  music programs, with the same answers from the firmware and golemd.
  - **OPL3:** each instrument of the working bank, byte by byte or whole
    (heard at once), the bank's header and directory, and the whole bank
    uploaded or downloaded as a WOPL file. An uploaded or edited bank lasts
    until another bank is chosen, across songs.
  - **MT-32:** its memory with Roland's addresses (patches, timbres, rhythm,
    system), read and written; the ROM timbres, read-only; the whole memory
    as a `.SYX` dump of DT1 messages (17841 bytes), downloaded or uploaded,
    checked whole before any of it is applied.
  - **FluidSynth:** reverb, chorus (with its type), polyphony and gain, and
    the effects as a SoundFont profile (`.cfg`, the format of mt32-pi's
    profiles), downloaded or uploaded.
  - **Engine settings:** MT-32 gain, reverb gain, resampler quality, reversed
    stereo and a forced reverb; OPL3 emulator, chips and gain.
- **`.gparam`:** the protocol from the command line: `info`, `get`, `set`,
  `put` and `save` (an OPL3 bank, `mt32` dump or `fx` profile) and `sbi`
  (a Sound Blaster `.SBI` instrument into the OPL3 bank, as a program or a
  drum). Numbers are hexadecimal. Examples in `docs/programming.md` (3.4).
- **`gp_*` library for programs:** `lib/gparam.s` (assembler, with the
  framing, checksums and waiting done once per frame) and, for ZX Basic,
  loadable banks `GPAR4000.BIN` ... `GPARE000.BIN` with `lib/gparam.bas`.
  With GSEQ playing, the library queues its messages in GSEQ
  (`gs_send_long`), which sends each one whole between the music.
  *[checked in the simulator; `.gparam`, built on it, on hardware]*
- **`.golem play file.mid bank`:** a number after the file chooses the OPL3
  bank first: `.opl3 play doom.mid 72`.
- **`tools/golembank.py`:** OPL3 banks on the PC: a new WOPL bank, `.SBI`
  instruments added to it as programs or drums, and its list.

### Changed

- With firmware golem-1.3.0, `.golem set fx on` no longer forces FluidSynth's
  reverb and chorus on: they are as the SoundFont's profile (or what was
  written with `.gparam`) says. `off` still silences both.

### Known issues

- A faint click can be heard when a game or `play` resets the MT-32 while the
  reverb of the previous music is still sounding (from 1.2.0).
- The firmware answers native MT-32 requests (RQ1, used by MT-32 editors) as
  an MT-32 does, but no Next program sends them yet: checked in host tests
  only.

### Tested

On hardware, 8 and 9 November 2026, by Javier: ZX Spectrum Next, Golem on a
Raspberry Pi 4, firmware golem-1.3.0 (its last test build).

- `.gparam info`, `get` and `set` on the settings and the OPL3 instruments
  (heard at once), errors with their position, `sbi` as a program and as a
  drum, `save` and `put` of the OPL3 bank (also across songs), `play` with
  a bank.
- MT-32: the memory read and written (a timbre name written by a song,
  changed and restored), ROM timbres, `save mt32` and `put mt32`.
- FluidSynth: reverb and chorus on and off, room size by ear, `save fx` and
  `put fx`.
- What 1.2.0 did, again: `play` on the three engines, `.golem status`, `set`,
  `bank`.
- Not checked on hardware: the `gp_*` library from a program of its own
  (ZX Basic or assembler), GSEQ long messages, native RQ1, a Pi 3.

## 1.2.0 — 21 October 2026

Use it with the Golem firmware golem-1.2.0 (https://github.com/malandante/mt32-pi/releases),
the first published since golem-1.0.1: `.golem usb`, `set`, `save`, `bank`
and `loud` need it, and an older firmware answers "firmware too old".

### New

- **`.golem usb [off|on|bridge]`:** MIDI from the Next also goes to USB MIDI
  devices on the Pi (`on`), or only to them (`bridge`, the Golem stays
  silent). Without a word it reports the mode and the number of devices.
- **`play` resets the synth before each song** (MT-32 reset and GM System
  On), so SysEx loaded by one song no longer changes the next one.
  **`.golem reset`** does the same on demand.
- **A MIDI keyboard on the Pi is heard between programs:** with the Golem
  output, the driver leaves the Pi's audio on after a program ends;
  `.golem output golem` turns it on at once (put it in the autoexec).
- **`.golem set volume|fx|channels|thru|keys [value]`:** settings kept by the
  Golem firmware, which survive `play` and the reset SysEx of songs: master
  volume 0–100 (what a Pi HAT's encoder changes), FluidSynth reverb and chorus
  on/off, MT-32 channels standard/alternate (keyboards fixed on channel 1),
  USB keyboard thru, and `keys`: a USB keyboard on the Pi also reaches the
  Next, for programs that read MIDI. Without a value it reports.
- **`.golem save [clear]`:** the Golem keeps its current settings (engine,
  ROM set, SoundFont, `set` and `usb`) for its next start, in `golem.cfg` on
  the Pi's SD card; `clear` deletes it.
- **MIDI input for programs** (`lib/midiin.bas`, `lib/midiin.s`): whole MIDI
  messages from a USB keyboard on the Golem (`.golem set keys on`) or a DIN
  keyboard on a joystick port's MIDI IN, with running status, real-time bytes
  and SysEx handled and the Golem's replies dropped. **`.midimon`** (and its ZX
  Basic version `examples/midimon.bas`) shows what arrives, in hexadecimal.
  *[`.midimon` checked on hardware; the ZX Basic version, pitch bend and the
  modulation wheel only in the simulator]*
- **Help on the Next:** `.golem` alone prints a one-line summary; the full help
  is `GOLEM.GDE` (copy it to `c:/docs/guides/`), opened with `.guide golem`.
- **`.golem set loud on`:** the Golem louder without distortion, through a
  limiter, so a game's music is not buried under its PCM effects through
  HDMI (where the Next gives the Golem half the weight of its DAC). Needs
  firmware golem-1.2.0.
- **OPL3 engine:** `.golem engine opl3` (or **`.opl3 play song.mid`**) plays
  General MIDI with OPL3 FM synthesis, the sound of a Sound Blaster 16, on
  the Golem (libADLMIDI, Nuked OPL3 emulator); `.golem bank` chooses
  one of its 79 instrument banks, or your own WOPL banks from the `opl3`
  folder of the Pi's SD card (79 onwards). `.golem status` names it.
  Needs firmware golem-1.2.0.
- **`DRY.MID` and `EFFECTS.MID`** (package `midi/` folder): reverb and chorus
  off, and back, for other players; with `.golem`, `set fx` lasts longer.

### Fixed

- Stopping `.golem play` with SPACE could leave notes sounding: with SPACE
  still held, the cleanup gave up as soon as it had to wait for the driver,
  and the Note Offs reached channels 0-6 only. Channels 8-16 (drums included)
  kept their notes. The whole sweep is now sent.
- `.golem note` lasted about 1% too long: it counted 50 frames per second
  instead of real milliseconds.
- With a joystick output, the port stays in UART mode after a program ends:
  outside UART mode pin 7 carries Mega Drive pad scans that a synth could take
  for MIDI.
- `.golem status` could say "session in use" when it was free.
- In VGA 1–6 (`REG 17`) the Next runs from a faster clock (up to 33 MHz in
  VGA 6) and `.golem play`, `.golem note` and `.gsq` played faster, up to 18 %.
  They now read the video timing and keep real milliseconds in all of them.
  HDMI and VGA 0 were already right. *[checked in the simulator; pending a
  check on a VGA monitor]*

### Changed

- Shorter messages (`MT32`, `FS`, `Accel.`…), the same on screen.

### Documentation

- User guide: listen through HDMI; the Next's minijack crackles on quiet
  sounds (it is the Next's converter); TV game mode against keyboard delay;
  keyboards fixed on channel 1 and `.golem set channels alt`; which channel
  a USB keyboard should use.
- Programmer's guide: quick start for Golem music in a game.

### Known issues

- A faint click can be heard when a game or `play` resets the MT-32 while the
  reverb of the previous music is still sounding (the Golem cuts that tail
  at once). Planned for 1.2.1.
- With the Next's sound through the Pi (firmware `next_input`, experimental),
  nothing of the Next reaches the Pi after a reset until a `.golem` command:
  put `.golem status` in the autoexec.
- Clicks that only come and go, louder with `loud on`, are a loose contact on
  the Golem cable: moving it makes them (the Pi's own output was captured
  clean while they were heard).

### Tested

On hardware, 18 and 21 October 2026, by Javier: ZX Spectrum Next through
HDMI to a TV, Golem on a Raspberry Pi 4, firmware golem-1.2.0, a USB MIDI
keyboard on the Pi.

- `play` with the synth reset, `.golem usb`, the Pi's audio after a program,
  `.golem set` (volume, fx, channels alt with Monkey Island, thru, keys,
  loud), `.golem save`, the help and `GOLEM.GDE`, built with SNasm.
- `.golem note` and `play` timing through HDMI; `.midimon` with the keyboard.
- OPL3: songs on banks 72, 58 and others with the Nuked emulator, stopping
  with SPACE at many moments (nothing left sounding), `.golem bank` with the
  built-in banks and a WOPL file, `.golem status` with the bank.
- `loud`: level measured on the Next (`REG 44`), gain 4.0 chosen by ear with
  a game's MT-32 music against its PCM effects; MT-32 + PCM + AY together
  through HDMI.
- Not checked on hardware: VGA modes (no monitor at hand), a Pi 3, the
  ZX Basic MIDI monitor, pitch bend and the modulation wheel.

## 1.1.0 — 13 October 2026

### New

- **MIDI out through a joystick port.** `.golem output left` or `right` sends
  the MIDI out of pin 7 of that port, for an external MIDI synth without a Pi;
  `.golem output golem` goes back to the Golem and `.golem output` reports the
  current choice. It applies to everything that uses the driver (`.golem`,
  `.gsq`, games) until the driver is uninstalled or the Next restarts. With a
  joystick output, `.mt32` and `.gm` do not ask the Golem first. The signal is
  3.3 V and the cable is not ready yet: do not wire a MIDI DIN cable to the
  joystick port yourself.
- **Driver ABI 0.3.** New function `SET_OUTPUT` (7). `QUERY` returns
  `DE=$0003`, the capabilities in `L` (new bit 2) and the output in `H`.
  `STATUS` returns the raw UART status byte in `B` (receive errors). ABI 0.2
  programs work unchanged.
- `.golem status` shows the output and warns about receive errors
  ("RX errors").
- `.golem play` (and `.mt32`/`.gm play`) says `Golem: playing (SPACE stops)`
  once the file is loaded and the song starts. The MIDI output is unchanged.
- Programmer's guide (`docs/programming.md`, also in the SD package): dot
  commands from BASIC, the GSEQ library from ZX Basic and assembler, and the
  driver calls.

### Documentation

- User guide: engine, ROM set and SoundFont chosen from the Next are not saved
  on the Pi; its defaults come from `mt32-pi.cfg`.
- User guide: with the MT-32 engine, `.golem note` needs a channel from 2 to 10;
  channel 1 is silent.

### Tested

- **CSpect:** driver state preservation, API errors, full FIFO and partial
  writes, missing and already-taken driver ID.
- **ZX Spectrum Next** (core 3.02.01, 50 Hz, HDMI) with the Golem on a
  Raspberry Pi: byte-exact output through pin 7 of each joystick port
  (LA1010, `tests/hardware/results/2026-10-13-joystick-output/`), back to the
  Golem with nothing on the joystick, and `.golem status` with the Golem on.

### Known limitations

- The driver ID `$2D` is still experimental.
- The joystick output has no cable yet and has not been tried with a real
  synth.
- With the Pi switched off, `.golem status` says "no answer", the same as with
  an external synth: the receive line stays idle, so the driver cannot tell
  them apart.
- A note held by the Golem when the Next is switched off mid-song can sound
  again later; only restarting the Pi clears it.

## 1.0.0 — 8 October 2026

First public release.

### Contents of the SD package

| File | Goes to | What it is |
| --- | --- | --- |
| `nextzxos/GOLEM.DRV` | `c:/nextzxos/` | NextZXOS driver: sends MIDI to the Golem and reads its replies (ABI 0.2 in 1.0.0). |
| `dot/GOLEM` | `c:/dot/` | Plays MIDI files (SMF 0/1, up to 24 tracks and 1 MB) and test notes; sets the Golem engine, ROM set and SoundFont; `status` asks the Golem for its state. |
| `dot/MT32`, `dot/GM` | `c:/dot/` | The same command; `play` and `note` first switch the Golem to MT-32 or to General MIDI. Without a Golem answer they play anyway, for an external synth. |
| `dot/GSQ` | `c:/dot/` | Plays GSEQ files (P pauses, SPACE stops). |
| `lib/GSEQ*.BIN`, `lib/gseq.bas`, `lib/gseq.s` | your program | GSEQ music library: one 8K bank per slot address, a ZX Basic binding and the assembler source. |
| `tools/gseq.py` | your PC | MIDI to GSEQ converter (Python 3). |
| `docs/` | — | User guide (English and Spanish), GSEQ format and API, driver API, Golem protocol. |
| `SHA256SUMS` | — | Hashes of every file in the package. |

The package is built by `tools/release/build_release.py` from the tagged
sources. The CI release build uses sjasmplus 1.24.0; SNasm gives the same
binaries (`--assembler snasm`), which can be checked against `SHA256SUMS`.

### Tested on hardware

- **Setup:** ZX Spectrum Next, core 3.02.01, HDMI, with a Raspberry Pi 3
  running the Golem firmware (mt32-pi 0.13.1 plus the Golem control protocol),
  over UART and I²S.
- **Synthesis and control:** MT-32 and General MIDI playback; engine, ROM set and
  SoundFont changes; `.golem status`.
- **Game music:** the GSEQ library playing the music of a full game in
  development, with pause, song changes and sound effects.
- **Analyser captures of the Next UART output** (LA1010, through the joystick
  port, `tests/hardware/results/2026-10-08-joystick/`):
  - Byte-exact output for notes, test songs and SysEx, at 31250 baud.
  - Event timing at 50 and 60 Hz: intervals exact to 0.05 ms and run-to-run
    jitter under 0.15 ms.

### Known limitations

- The driver ID `$2D` is still experimental; an official ID is being requested
  from the NextZXOS maintainers. Programs should keep calling the driver through
  the constants in `lib/mt32_api.inc`.
- The Golem side (its UART replies and the I²S audio) has been tested by ear
  and by protocol behaviour, not yet captured with the analyser. Tests so far
  used a Raspberry Pi 3; a Pi 4 is expected to behave the same but has not been
  measured.
- MIDI out through the joystick port works at the signal level
  (`REG 11,161`, 3.3 V) but needs a cable that does not exist yet; it is not
  supported in this release (see 1.1.0).
- A note held by the Golem when the Next is switched off mid-song can sound
  again later; no MIDI message clears it, only restarting the Pi.

### Licences

golem-next is MIT licensed. The Golem firmware is a separate program under
GPL-3.0; its source is at https://github.com/malandante/mt32-pi. No Roland ROMs,
SoundFonts or commercial music are included.
