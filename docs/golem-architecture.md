# Golem MIDI: minimal architecture

*Versión en español: [es/golem-architecture.md](es/golem-architecture.md).*

Status: scope decision of 2026-10-03. This extension keeps the MT-32 path
already validated; it does not replace it or reopen its closed decisions.

## v1 aim

Golem is an external module based on a Raspberry Pi 4 that receives MIDI 1.0
in real time from the ZX Spectrum Next and produces audio with exactly two
engines:

- Munt, with MT-32 and CM-32L;
- FluidSynth, with SF2/SF3 SoundFonts.

Not part of v1: Nuked SC-55, OPL/FM/DX7, synthesis on the Z80N, PCM
streaming, stand-alone file playback on the Pi, or an internal NextPi backend.

## Layers

```text
game / cooperative sequencer
        |
        | Golem MIDI API: MIDI messages and administrative selection
        v
small Z80N client (helpers over raw MIDI writes)
        |
        | M_DRVAPI: ACQUIRE / partial WRITE and READ / STATUS / RELEASE
        v
GOLEM.DRV, UART transport 31250 8N1
        |
        | MIDI 1.0 + Golem v1 administrative SysEx
        v
Golem Pi 4 + mt32-pi v0.13.1
        |                         |
        v                         v
Munt (MT-32/CM-32L)       FluidSynth (SF2/SF3)
        \_________________________/
                    |
                    v
              I2S audio return
```

The important boundary already exists: the resident driver does not know
which synthesiser is on the other side. It only sets up and feeds the UART
both ways. The SMF parser, the reply parser, the time-outs and the engine
policy belong to the client.

## What is kept

- The earlier experimental ABI keeps its numbers; `READ=6` is added at the end.
- Partial writes and reads of up to 16 bytes, with no waiting inside the driver.
- Standard binary MIDI, transparent SysEx and a bandwidth of 31250 bit/s.
- `.MT32 play`, its fixtures, the 1 ms scheduler and all the Munt/MT-32
  regression tests.
- The CSpect→TCP bench and the exact captures. Munt is still the first path
  for integration and demonstration.
- The separation between transport and sequencing. Future in-game playback
  will still be cooperative, with a bounded budget.

## Names and compatibility

Since 7 October 2026 (#76) the repository is called **golem-next** and the
driver **`GOLEM.DRV`**. The layer games will see is called the **Golem MIDI
API**. The driver's experimental ID and the ABI's `MT32_*` constants do not
change: renaming them before freezing the ABI would only break clients.

The main command is `.GOLEM`, which does not touch the synthesiser's engine.
`.MT32` and `.GM` are the same command with one difference: before `play` and
`note` they ask a Golem for the MT-32 or FluidSynth engine (`SET_SYNTH`) and
wait until it is ready. If nothing answers ACCEPTED within 10 frames (200 ms
at 50 Hz), or the driver has no RX, it is taken for an external synthesiser
and they play anyway; an ERROR from the Golem stops the command. All three
come from `src/dot/golem_cli.s` with `CLI_ENGINE` 0, 1 and 2.

## Planned public API

The primitive is sending a raw MIDI prefix through `WRITE`. The higher-level
functions will be small helpers, not new resident functions of the driver:

```text
golem_init / golem_release
golem_try_send(buffer, length)       -> bytes accepted
golem_try_receive(buffer, capacity)  -> bytes received
golem_update                         -> transaction state
golem_note_on / golem_note_off
golem_program_change
golem_control_change
golem_pitch_bend
golem_sysex
golem_select_mt32 / golem_select_fluidsynth
golem_select_soundfont(index)
```

`try_send` keeps the non-blocking behaviour. A client library may also offer
`pump/update`, with bounded work and no busy waiting, to fit into a game's
loop. The exact register and memory convention will be frozen in M6, together
with the official NextZXOS ID.

Engine and bank selections are Golem administrative commands expressed as
mt32-pi SysEx. They are not Program Changes and must not be hidden inside the
music files.

## Confirmed switching

The fork `malandante/mt32-pi` adds a two-way control channel over the same
MIDI UART. A request carries the signature `GLM`, a version, a transaction and
a command. The Pi answers `ACCEPTED` before acting and ends with `READY` or
`ERROR`; `GET_STATUS` ends with `STATUS`. Golem only accepts replies whose
version, transaction and command match, and does not mistake an empty TX for
success.

The resident part exposes RX without blocking; the bounded wait and the parser
stay outside. The diagnostic CLI uses a window of 1500 frames (25–30 s),
enough for a load from the SD card. The future cooperative API will advance
the same state machine through `update`, without stopping the game's loop.

## Reproducible SoundFonts

mt32-pi scans the valid SoundFonts at start-up and sorts them
lexicographically. The Golem's SD card must fix names with stable prefixes,
for example `000-GeneralUser.sf2`, `010-Orchestral.sf2`, and generate a
manifest with index, name, licence and SHA-256.

The Golem protocol encodes the index in two seven-bit bytes and covers the
whole current catalogue of up to 512 SoundFonts. The CLI keeps the 0–127 limit
for now, until its decimal parser is widened and tested; it is not a limit of
the wire format.

## Product SD card

The reproducible image will fix a version and hash of mt32-pi, configuration
for the Pi 4, GPIO UART input, I2S audio, the default engine/bank and a
SoundFont manifest. It will contain no Roland ROMs and no SoundFonts without a
licence to redistribute. FluidSynth must start legally without ROMs. Munt will
only be enabled when the user provides compatible ROMs.

## Decisions pending before freezing the API

1. Settle on a 2 or 4 GB Pi 4 after measuring the target SoundFonts; it does
   not affect the Next's protocol.
2. Widen the CLI parser to indices 0–511 and test the ends of the catalogue.
3. Get a NextZXOS driver ID and freeze the calling convention in M6.
4. Choose redistributable SoundFonts and complete the licence review.
   mt32-pi is GPLv3 and its logo cannot be used commercially without
   permission; Golem must not use that logo, and its distribution must comply
   with the licence.
5. Fix the version of the mt32-pi fork. Upstream says there will probably be
   no more releases, so the image must not depend on implicit future updates.

The publication policy is not to create a release tagged as public until both
paths are validated on hardware. The repository and its existing history are
not rewritten.
