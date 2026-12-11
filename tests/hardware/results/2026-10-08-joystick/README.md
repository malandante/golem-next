# Hardware session of 8 October 2026: MIDI through the joystick port (#64)

*Versión en español: [es/README.md](es/README.md).*

## Set-up

| Item | Value |
| --- | --- |
| golem-next | `main` at `4aed645` (#78 merged): `GOLEM.DRV`, `.GOLEM` |
| Next core | 3.02.01 (`REG 1` = 50 = `$32`, `REG 14` = 1) |
| Video | 50 Hz, HDMI |
| Mode | `REG 11,161` (`$A1`): joystick I/O on, UART on the left port, the Pi's UART |
| Analyser | Innomaker LA1010, KingstVIS; CH0 on pin 7 of the left joystick port, GND on pin 8 |
| Sampling | 1 MHz (32 samples per bit) |
| Decoder | UART 31250 baud, 8N1, LSB first, not inverted, no autobaud |

The Pi and its cable were not touched. With the UART diverted to the joystick
port the Pi gets nothing, so these captures measure the Next's output, not
the Golem.

## Results

| Capture | Command | Result |
| --- | --- | --- |
| `joy-nota-165.csv` | `.golem note 60 100 1 1`, threshold 1.65 V | Exactly 150 bytes: `90 3C 64`, `80 3C 00` and the 16-channel clean-up. Note On → Note Off: 999.6 ms. |
| `joy-nota-400.csv` | The same command, threshold 4.0 V | Only framing errors: the high level does not reach 4 V. **Pin 7 gives 3.3 V.** |
| `joy-test1.csv` | `.golem play "c:/TEST1.MID"` | **PASS**: oracle `test1`, exactly 344 bytes (`joy-test1.json`). |
| `joy-testsyx.csv` | `.golem play "c:/TESTSYX.MID"` | **PASS**: oracle `testsyx`, exactly 350 bytes (`joy-testsyx.json`). |
| `joy-testtim-50hz.csv` | `FOR i=1 TO 10: .golem play "c:/TESTTIM.MID": NEXT i` | **PASS**: 10 repeats (profile `smf`) within ±50 ms (`joy-testtim-50hz.json`). |
| `joy-testtim-60hz.csv` | `10 REG 5,REG 5+4: FOR i=1 TO 10: .golem play "c:/TESTTIM.MID": NEXT i: REG 5,REG 5-4` and `RUN` | **PASS** in the 7 repeats captured (`joy-testtim-60hz.json`); the capture has no more (see below). |
| `joy-testtim-60hz-b.csv` | The same, with `POKE 23692,255` before the loop and before each `play` | **PASS**: 10 repeats within ±50 ms (`joy-testtim-60hz-b.json`). |

- **Baud rate:** between consecutive bytes, 320.04 µs on average (320 to
  321 µs) in the four valid captures, about 31 246 baud. The difference from
  31 250 (0.013 %) is within the 1 µs resolution and the analyser's clock. No
  framing or parity error at all at 1.65 V.
- **Timing at 50 Hz:**
  - The worst absolute error (p95) is 2.15 ms, and the variation between the
    ten repeats 0.13 ms peak to peak.
  - The error is stable: about −2.1 ms on the Note Offs and about −1.1 ms on
    the Note Ons that follow them in the same millisecond, which go out
    0.96 ms (three bytes) later. It is a fixed offset from the first event of
    each repeat, not instability.
  - Since #57, `play` always runs at 28 MHz, so H4's speed matrix comes down
    to 50 and 60 Hz.
- **Timing at 60 Hz:**
  - The constant offset is −11.1 ms (−10.1 ms on the Note Ons), and the
    variation between repeats 0.012 ms peak to peak over the 10 repeats of the
    second capture (0.013 ms over the 7 of the first).
  - The intervals between events are exact: from C off to D off, 400.05 ms
    (400 expected), and from D off to E off, 999.95 ms (1000 expected).
  - The analyser measures each event from the first one of the repeat, so a
    first Note On that goes out late shows up as the same negative error on
    all the others. It is a start-up delay (about 11 ms, two thirds of a
    16.7 ms frame; about 2 ms at 50 Hz), not a tempo error.
  - The capture only has 7 of the 10 repeats: the last byte comes at 18.8 s
    of the 30 recorded. The 7 are complete. The “Golem: loading” and
    “playback finished” messages filled the screen and NextBASIC stopped at
    “Scroll?”; with the screen off at 60 Hz it was not seen in time. It is not
    a failure of the player. The second capture (`joy-testtim-60hz-b.csv`)
    repeats the run with `POKE 23692,255` (the ROM's SCR CT variable), which
    avoids the question, and has all 10 repeats.

## Conclusions for #64

1. Core 3.02.01 has register `$0B`, and `REG 11,161` takes the Pi's UART out
   through pin 7 of the left joystick port, with the same bytes and times as
   through the header.
2. The output is **3.3 V**: the cable to a MIDI DIN has to follow the 3.3 V
   variant of the MIDI specification or carry a buffer (a 74HCT powered at
   5 V, for example). Before designing it, the voltage on pin 5 of the
   joystick port must be measured.
3. CTS_n (pin 6) was floating and did not block the transmission.

## Not included

- The `.kvdat` sessions are on the user's PC, in `C:\golem-evidencia\`.
- The Pi's side (H3, the Golem's replies, and H5, I²S): it could not be
  probed with both connectors taken by the cable. Still to do with a T
  adapter.
