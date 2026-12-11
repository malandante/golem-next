# `GOLEM.DRV` ABI changelog

*Versión en español: [docs/es/ABI_CHANGELOG.md](docs/es/ABI_CHANGELOG.md).*

The driver was called `MT32.DRV` until 7 October 2026 (#76). Renaming the file
does not touch the ABI: same ID, functions, `MT32_*` constants and
`DE=$0002`. The entries below keep the name of their date.

The ABI is identified by `DE` in `QUERY` (`MT32_ABI_VERSION`, major.minor) and
by the capabilities in `HL`. Full contract: [docs/driver-api.md](docs/driver-api.md).
Until M6 the numbers may change, and the ID `$2D` is still experimental.

## 0.3, revision of 2026-10-16 (#107)

- With output to the header, `RELEASE` leaves NextReg `$A2=$D2` (the Pi's
  I²S on) instead of restoring it. Before, the Pi's sound only came into the
  Next while a program had the driver acquired: a MIDI keyboard connected to
  the Pi reached the synth (checked on the Next with a Fatar through a UM-ONE)
  but could not be heard. Nothing changes with output to a joystick port.
  Comparison in the simulator: 5120 scenarios, 0 differences except `$A2` and
  the internal value `RELEASE` leaves in `L`. No change of number.

## 0.3, revision of 2026-10-15

- With output to a joystick port, `RELEASE` leaves NextReg `$0B` in UART mode
  instead of restoring it: outside that mode pin 7 carries the Mega Drive pad
  polling (bursts of 9 µs pulses measured on the Next), which an external
  synthesiser could take for MIDI. Nothing changes with output to the header
  (comparison in the simulator: 5120 scenarios, 0 differences except the
  internal value `RELEASE` leaves in `L`). No change of number: it only
  affects the joystick output, which has no cable on sale yet.

## 0.3, 2026-10-12 (#64)

- New function `SET_OUTPUT=7`: `E=0` Accelerator header (Golem), `1` left
  joystick port, `2` right. It applies from the next `ACQUIRE` on and while
  the driver is installed.
- `QUERY` returns `DE=$0003`; the capabilities move to `L`, and `H` carries
  the NextReg `$0B` value that `ACQUIRE` will write (`0`, `$A1` or `$B1`).
- Capability `MT32_CAP_OUTPUT_SELECT` (`$0004`).
- `ACQUIRE` saves and writes NextReg `$0B`; with output to a joystick port it
  does not touch `$A2`. `RELEASE` restores `$0B`.
- `STATUS` returns in `B` the UART status byte (`$133B`) untouched, with the
  receive error and *break* bits (#17); `C` does not change.

A 0.2 client needs no changes: functions 0 to 6 do not change, the major is
still 0, and a client that reads the capabilities from `L` (or from `HL` with
the high byte zero, as in 0.2) only has to stop expecting `H=0`.

## 0.2, revision of 2026-10-05 (#35)

No interface changes: same functions, numbers, error codes, capabilities and
`DE=$0002`. The behaviour changes:

- `ACQUIRE` saves NextReg `$A2` and writes `$D2` (I²S reception from the Pi);
  `RELEASE` restores it.
- `WRITE`, `STATUS`, `DRAIN_STATUS` and `READ` select the Pi UART on entry and
  restore the caller's selection on exit. `STATUS` always reports the Pi
  UART, also without acquiring.
- `RELEASE` restores the UART selection without writing divisor bits: the
  Pi's stays at 31250 and the ESP's is not touched.

A 0.2 client needs no changes. If it wrote `REG 162,210` (`$A2`) by itself,
it can stop doing so.

## 0.2, 2026-10-03 (`7fdba12`)

The version the first clients fix on.

- New function `READ=6`, non-blocking, at most 16 bytes per call.
- `STATUS` adds bit 3 (RX has data).
- Capability `MT32_CAP_RX_NONBLOCKING` (`$0002`).
- Functions 0 to 5 keep their number.
- Pointer convention made clear: `HL` in dot commands, `IX` in programs.

## 0.1

`QUERY`, `ACQUIRE`, `WRITE` (partial write, at most 16 bytes), `STATUS`,
`DRAIN_STATUS` and `RELEASE`. Capability `MT32_CAP_PARTIAL_WRITE`.
