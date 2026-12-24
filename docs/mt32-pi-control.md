# Golem two-way control for mt32-pi

*Versión en español: [es/mt32-pi-control.md](es/mt32-pi-control.md).*

Status: experimental protocol v1, implemented on 2026-10-03 in the fork
`malandante/mt32-pi`, branch `golem-control-protocol-v1`. The ID `$7D` is the
one for development use; the choice of a production MIDI ID is postponed.

## Compatibility

The fork keeps mt32-pi v0.13.1's official five-byte SysEx messages unchanged
(`F0 7D 01|02|03 xx F7`). Golem uses a space of its own, told apart by the
ASCII signature `GLM`; music and Roland SysEx pass through untouched. Only the
serial MIDI input produces replies, so the Pi never answers USB/RTP commands
to a UART that did not send them.

## Format

```text
request:  F0 7D 47 4C 4D 01 tt cc [payload] F7
reply:    F0 7D 47 4C 4D 01 tt rr cc [payload] F7
```

All the fields inside are seven-bit SysEx data. `01` is the version, `tt` the
transaction, `cc` the command and `rr` the kind of reply.

| Command | Value | Request payload |
| --- | ---: | --- |
| `GET_STATUS` | `00` | none |
| `SET_SYNTH` | `01` | `00` Munt, `01` FluidSynth, `02` OPL3 (firmware golem-1.2.0), `03` MiniSynth, `04` DX7, `05` drums (firmware golem-1.5.0) |
| `SET_ROM` | `02` | `00` old, `01` new, `02` CM-32L |
| `SET_SOUNDFONT` | `03` | 14-bit index: low 7, high 7 |
| `SET_USB_OUT` | `04` | `00` off, `01` on, `02` bridge, `7F` query only |
| `SET_PARAM` | `05` | parameter, value (`7F` query only) |
| `SAVE` | `06` | `00` save to `golem.cfg`, `01` delete it |

| Reply | Value | Payload |
| --- | ---: | --- |
| `ACCEPTED` | `40` | none |
| `READY` | `41` | value applied |
| `ERROR` | `42` | error code |
| `STATUS` | `43` | capabilities and state, seven bytes |

Errors: `01` malformed request, `02` unsupported version, `03` unknown
command, `04` invalid parameter, `05` resource not available and `06`
operation failed.

The `STATUS` payload holds the capabilities (low, high), which of Munt,
FluidSynth, OPL3, MiniSynth, DX7 and drums are available (bits 0-5), the active engine, the
active ROM set and the SoundFont index (low, high). `7F` or `3FFF` means not
available where that applies.

`SET_USB_OUT` (firmware golem-1.1.0, capability bit 4, #85) decides whether
MIDI from the Next also goes out to the Pi's USB MIDI devices: `on` with the
synth playing, `bridge` with the synth silent. Its `READY` carries two bytes:
the active mode and the number of USB MIDI devices. `7F` changes nothing and
the client takes any mode in the `READY`. An older firmware answers
`ERROR 03`.

`SET_PARAM` (firmware golem-1.1.0, capability bit 5) changes a firmware
setting; `.golem set` uses it. Its `READY` carries two bytes: the parameter
and its current value. With value `7F` nothing changes and the client takes
any value.

| Parameter | Value | Range | What it changes |
| --- | ---: | --- | --- |
| volume | `00` | 0–100 | master volume of all the engines (as the buttons and the knob) |
| fx | `01` | 0/1 | FluidSynth reverb and chorus on every channel |
| channels | `02` | 0/1 | MT-32 channels: standard 2–10 or alternate 1–8 and 10 |
| thru | `03` | 0/1 | the USB MIDI input also to the USB devices |
| keys | `04` | 0/1 | the USB MIDI input also to the Next, through the UART |
| bank | `05` | 0–127 | OPL3 engine bank: 0–78 built in, 79 on the `.wopl` files in `SD:opl3/` (firmware golem-1.2.0) |
| loud | `06` | 0/1 | the synth louder, through a limiter (firmware golem-1.2.0) |
| patch | `07` | 0–127 | the active engine's: with DX7, the program of all 16 channels (voice 0–31 of the cartridge and the three after it); with the drums, the kit of all 16 channels (0 the Golem's own, 1–31 the folders of `SD:drums/`); otherwise the MiniSynth patch 0–47, `SD:minisynth/patchN.txt` (firmware golem-1.5.0) |
| cartridge | `08` | 0–127 | DX7 cartridge of all 16 channels, the `.syx` files of `SD:dx7/` in name order; `05` with none on the card (firmware golem-1.5.0) |
| audio | `09` | `00`, `01`, `02`, `04`, `05` | the audio route: bits 0–1 `output_device`, 0 PWM (the Pi's jack), 1 the Pi's HDMI, 2 I²S (back to the Next); bit 2 the Next's own sound mixed in (`next_input`; not with I²S, `06` gets `04`). A new route is saved to `golem-audio.cfg` and the Pi restarts about 250 ms after `READY` (firmware golem-1.5.0) |
| cpu | `0A` | read-only | the CPU clock now, in 25 MHz steps (`18` = 600 MHz, `3C` = 1500 MHz) (firmware golem-1.5.0) |
| load | `0B` | read-only | percent of the time the Pi spends making the sound, over the last 20 ms of sound |
| peak | `0C` | read-only | the highest `load` since the last query of `0C`, which starts it again |
| temperature | `0D` | read-only | the SoC temperature in degrees C |
| gaps | `0E` | read-only | times the sound ran dry (silence went out) since the last query of `0E`, which starts it again |
| channel *n* | `10`–`1F` | `00`–`05`, `0F` | the mixer: engine of MIDI channel *n* (1–16), as `SET_SYNTH`, or `0F` the active engine; `05` if that engine is missing (firmware golem-1.5.0) |

With `keys` the firmware sends to the Next, through the same UART as the
Golem replies, the channel messages, system common messages and SysEx that
arrive by USB MIDI or Pisound. It sends them whole and from the same task as
the replies, so they never interleave; if they do not fit in the transmit
buffer they are dropped whole. It does not send real-time bytes (`F8`–`FF`).
A client that reads the UART must set Golem frames (signature `GLM`) apart
from the MIDI.

An unknown parameter or a value out of range give `ERROR 04`; `fx` without
FluidSynth or `channels` without the MT-32, `ERROR 05`. The settings last
until the Pi is switched off. The firmware keeps the MT-32 channels and
volume and sends them again right after every MT-32 reset SysEx
(`F0 41 1x 16 12 7F …`) and after a ROM change; `fx` is kept across
SoundFont changes.

`SAVE` (firmware golem-1.1.0, capability bit 6) writes `golem.cfg` on the
Pi's SD card with the engine, the ROM set, the SoundFont, the MT-32
channels, `usb_out`, `usb_in_thru` and, in the `[golem]` section, `volume`
and `effects`. It writes `golem.tmp` and renames it, so a failure leaves the
previous one. The kernel reads `golem.cfg` after `mt32-pi.cfg`, so its values
win. `01` deletes it. `READY` repeats the action; an SD card failure gives
`ERROR 06`.

## Rules

An administrative command succeeds only after `ACCEPTED` and the final
`READY` with the same version, transaction and command. `GET_STATUS` ends with
`STATUS`. `ERROR` is final even when it comes before `ACCEPTED`. Old or
unrelated replies are ignored; without a final reply the client times out.
An empty TX FIFO never counts as a confirmation from the other side.

`GOLEM.DRV` ABI 0.2 adds `READ=6`, non-blocking and limited to 16 bytes. The
driver does not know this grammar. `.GOLEM` builds the requests, reads RX
and waits up to 1500 frames; a future cooperative API will keep the state
machine but replace the foreground wait with an `update` call.

## Evidence

- Host tests: vectors shared with the fork, fragmented framing, noise, an
  old reply, `ACCEPTED→READY` order, `ERROR` and time-out.
- Two-way CSpect: four whole commands with `ACK/READY` and a final marker;
  repeated with replies of an old transaction injected.
- Negative CSpect: a remote `ERROR 05` gives control back without blocking.
- CSpect time-out: a request with no reply runs out its limit and gives
  control back; the next three commands complete and the marker is reached.
- The fork passed lint and the Pi 2, Pi 3-64 and Pi 4-64 builds, normal and
  HDMI, on GitHub Actions.

On 2026-10-14 the same dialogue worked on the Next with a Raspberry Pi 4
(firmware of malandante/mt32-pi#4): status, engine, ROM set, SoundFont and
`SET_USB_OUT`, checked by ear. Still to do: measure the I²S audio and the
SoundFont loading times on the Pi 4 with the analyser. CSpect checks the
software, not the cable, the electrical levels or the physical UART.
