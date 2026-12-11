# Hardware session of 13 October 2026: `.golem output` (#64, PR #89)

*Versión en español: [es/README.md](es/README.md).*

## Set-up

| Item | Value |
| --- | --- |
| golem-next | branch `feat/joystick-output` at `62fb871`: `GOLEM.DRV` of 598 bytes (ABI 0.3), `.GOLEM` of 7878 bytes |
| Video | 50 Hz, HDMI |
| Golem | Raspberry Pi with the usual 40-pin cable, MT-32 engine |
| Analyser | Innomaker LA1010; CH0 on pin 7 of the joystick port, GND on pin 8; 1 MHz; UART 31250 8N1, threshold 1.65 V |

Before, in CSpect with the same driver: `MTSTATE` (`F3 01 F9`), `MTAPIERR`
(`F6 F9`), `MTSTRESS` (20 × `F8` + `F9`), `MTNOID` (`F5 F9`) and `MTCOLLIDE`
(`F4` only): PASS.

## Results

| Step | Command | Result |
| --- | --- | --- |
| 1 | `.golem output` | “Golem (Accelerator header)”, the value on installing. |
| 2 | `.golem output left`, `.golem note 60 100 1 1` | `joy-left.csv`: exactly 150 bytes (`90 3C 64`, `80 3C 00` and the 16-channel clean-up), no framing errors, 320–321 µs between bytes. |
| 3 | `.golem output right`, the same note | `joy-right.csv`: the same 150 bytes through pin 7 of the right joystick port. |
| 4 | `.golem status` | Shows the output chosen and “no answer (off or external synth)”, as expected with the MIDI going elsewhere than the Pi. |
| 5 | `.golem output golem`, `.golem note 60 100 2 2` | It sounds on the Golem; nothing comes out of pin 7. `.mid` files play too. |

- In step 5, `.golem note 60 100 2` was tried first, on channel 1, and did not
  sound: the MT-32 does not receive on channel 1 (its parts are 2 to 10). It
  is not a fault; the guide now says so next to `note`.
- In step 4, `status` showed “left joystick port”. It is not recorded whether
  it was run after going back to `left`; the simulator checks that `QUERY`
  returns `$B1` (right) after `SET_OUTPUT 2`.

## Open observation

From Note On to Note Off there are 1009.5 ms in both captures (on 8 October,
at 50 Hz and with `REG 11,161` instead of the driver: 999.6 ms). It is within
`note`'s ±50 ms margin. Where those extra 10 ms come from is still to be seen.
