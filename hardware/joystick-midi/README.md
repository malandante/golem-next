# MIDI adapter for the joystick port (#64)

*Versión en español: [es/README.md](es/README.md).*

A DB9 → MIDI IN and MIDI OUT adapter, to use an external MIDI synthesiser
without a Golem (`.golem output left|right`).

**Status (2026-10-15): prototype design closed.** Schematic reviewed, assembly
plan checked pin by pin against the 74HCT125 and H11L1 datasheets, parts
ordered from Mouser. It still has to be built and given the tests at the end.
What is left open is only for the version for sale (section “For the version
for sale”).

## Measured on the Next (2026-10-08 and 2026-10-14)

| DB9 pin | Function with `REG 11` in UART mode | Measured |
| --- | --- | --- |
| 5 | +5 V | 5 V (multimeter) |
| 6 | UART CTS_n | left floating it does not block transmission |
| 7 | UART TX | 3.3 V high; exactly 31250 baud (analyser) |
| 8 | Ground | — |
| 9 | UART RX | 3.1 V idle, with an internal *pull-up* resistor; a 7→9 link returns the bytes |

Consequences:

- The output is 3.3 V: the 5 V MIDI current loop needs a stage in between (a buffer).
- Pin 5 gives 5 V: the adapter is powered by the port itself, with no supply.
- The input already has its *pull-up* to about 3.3 V inside the Next. The
  optocoupler only has to pull it to 0 V, and it never gets any voltage from
  the adapter.

## Proposed schematic

### MIDI OUT (Next → synthesiser)

```
 DB9 pin 7 (TX, 3.3 V) ──► buffer input, 74HCT (powered at 5 V)
                                  │
                           buffer output ──[220 Ω]── DIN pin 5
 DB9 pin 5 (+5 V) ─────────────────────────[220 Ω]── DIN pin 4
 DB9 pin 8 (ground) ──────────────────────────────── DIN pin 2 (shield)
```

- Values from the MIDI 1.0 specification for a 5 V transmitter: 220 Ω on
  pin 4 and 220 Ω on pin 5.
- The buffer does not invert. At rest the UART is high: the output is 5 V,
  the same as pin 4, and no current flows. A logic 0 takes the output to 0 V
  and about 5 mA flow through the receiver's LED.
- Buffer candidates: 74HCT125 or 74HCT244 (non-inverting), or two gates of a
  74HCT14 in series. The HCT family takes 3.3 V as a high level (2.0 V
  threshold) with a 5 V supply.
- A 100 nF capacitor between 5 V and ground next to the chip.
- 74HCT125: the OE pin (active low) of the buffer used, to ground; the inputs
  of the unused buffers to ground too, so they are not left floating. For the
  production board a 74AHCT1G125 (a single gate, SMD) will do.

### MIDI IN (synthesiser → Next)

```
 DIN pin 4 ──[220 Ω]──┬──► optocoupler LED anode
                      │
                   1N4148 (reversed, protects the LED)
                      │
 DIN pin 5 ───────────┴──► LED cathode
 (DIN pin 2 not connected: on a MIDI input the shield is not joined to ground)

 H11L1 optocoupler: VCC ← DB9 pin 5 (+5 V), GND ← DB9 pin 8,
                    output (open collector) ──► DB9 pin 9 (RX)
```

- With current through the LED (MIDI logic 0) the H11L1's output goes down to
  0 V. That is the polarity the UART expects.
- The output is open collector: it only pulls to ground, and the high level
  comes from the Next's internal resistor (3.1 V measured). Pin 9 never gets
  5 V.
- A 470 Ω resistor in series between the H11L1's output and pin 9: it
  protects the FPGA's input if something is connected wrongly. With the
  internal *pull-up* (tens of kΩ) the low level stays under 0.1 V.
- The 6N138 is ruled out as an alternative: its output needs a load resistor
  of a few kΩ to be fast, and here there is only the Next's weak *pull-up*.
- A 100 nF capacitor on the optocoupler's VCC.

## Form (decided 2026-10-15)

- A **cable** comes out of the Next, not a box plugged into the port: the
  connector on the Next's side is a **right-angle female DB9** (90° exit).
- It goes in the **left port** (`.golem output left`) with the cable going
  **out to the left**: it does not cover the right port and leaves the right
  side of the desk free for the mouse (most people are right-handed; NextDAW
  and other programs use a mouse). A single version of the cable; an exit to
  the front is ruled out because it gets in the way. Whoever plays with a
  joystick uses the right port; check how the joystick port is chosen in
  NextZXOS to explain it in the guide.
- The left port is the one marked **JOY 1** on the board (Javier's photo,
  2026-10-15, Next issue 4). In front of the Next there is only the
  right-angle connector and the cable lying to the left; the adapter's box
  sits on the desk to the left of the Next, where it is not in the way.
- A cable of about **15 cm** from the DB9 to the box.
- The box sits on the desk with the board: the prototype on perfboard; for
  sale, a custom board with the two female DINs soldered on it.
- DB9 hood: candidate CONEC `165X13219X` (plastic, 9 pos., "2 entries,
  hinged": exit at the end, parallel to the panel, or straight;
  43 × 19 × 15.5 mm, no screws). Out of stock at Mouser on 2026-10-15; the
  prototype goes without a hood (TE `5-747905-5` DB9 with heat-shrink).
  Alternative for production: a ready-made right-angle serial DB9 cable
  (exit to the left) cut at the other end.
- Mouser order for the prototype (2026-10-15, for 2 units): SN74HCT125N,
  H11L1M, Mill-Max 14- and 8-pin sockets, SDS-50J, 1N4148, Yageo 1/4 W
  220/470 Ω, KEMET C320C104K5R5TA, Adafruit Perma-Proto 1609, Hammond
  1591BSBK, TE 5-747905-5, and 10 Hirose DF11-12DP-2DS(52) for the link.
- Prototype: **cable fixed** to the board (the order has no male DB9 for the
  box), no hood on the DB9: TE `5-747905-5` with heat-shrink.

## The cable (prototype)

Four wires of about 15 cm from the female DB9 to the board; any 4-conductor
cable will do (shielded is better, from an old serial cable for example, with
the shield on pin 8). Pins 1–4 and 6 of the DB9 are left unsoldered.

| Female DB9 (to the Next) | Signal | On the board |
| --- | --- | --- |
| 5 | +5 V | left + rail, row 24 (circle 9) |
| 7 | Next TX | b4 (circle 1) |
| 8 | Ground | left − rail, row 21 (circle 8) |
| 9 | Next RX | j22 (circle 7) |

DB9 numbering: the one moulded in the plastic next to each solder cup.
Looking at the cups from behind, the row of 5 carries 1–5 and the row of 4
carries 6–9, but always check the moulded number: it is the same mirror
mistake as with the Golem cable.

From the cable to the box: a 5 mm hole in a short side, with a knot or a
cable tie inside so that a pull does not tear the solder joints.

## The DINs

The SDS-50J are PCB (right-angle) connectors, and their pins do not fall on
the 2.54 mm grid. In the prototype they are **glued inside** the long wall of
the box (a hole of about 16 mm for the mouth, hot glue or epoxy) and joined to
the board with wires:

| DIN | Pin | On the board |
| --- | --- | --- |
| OUT | 5 | a11 (circle 2) |
| OUT | 4 | a14 (circle 3) |
| OUT | 2 (shield) | left − rail, row 23 (circle 4) |
| IN | 5 | a16 (circle 5) |
| IN | 4 | a20 (circle 6) |
| IN | 2 and the metal shell | not connected |

Mark OUT and IN on the box. Numbering: the one on the SDS-50J drawing, not
from memory (on a 5-pin DIN the pins do not go in order round the arc:
1-4-2-5-3).

## Assembling the prototype on the Perma-Proto (2026-10-15)

Plan: `perma-proto-assembly.png` (source `.svg`, generated by
`tools/hardware/joystick_midi_layout.py`). Adafruit half-size Perma-Proto:
rows of 5 joined holes (a–e and f–j) and + and − rails on each side.

| Part | Holes |
| --- | --- |
| 14-pin socket (74HCT125), notch at the top | rows 3–9, columns e and f; pin 1 at e3 |
| 8-pin socket (H11L1 in its top 3 rows), notch at the top | rows 15–18; pin 1 at e15 |
| + links | left + rail ↔ right + rail (row 1); a6, a12, j3, j4, j7, j15 to the + rail |
| − links | left − rail ↔ right − rail (row 2); a3, a7, a9, j5, j8, j16 to the − rail |
| R2 220 Ω | c5 – c11 |
| R1 220 Ω | d12 – d14 |
| R3 220 Ω | c15 – c20 |
| R4 470 Ω | i17 – i22 |
| D1 1N4148 | b15 (band) – b16 |
| C1 100 nF | right + rail – right − rail, row 6 (next to the 74HCT125) |
| C2 100 nF | h15 – h16 |
| Wires | DB9-7 → b4; DB9-9 → j22; DB9-8 → − rail; DB9-5 → + rail; DIN OUT-5 → a11; DIN OUT-4 → a14; DIN OUT-2 → − rail; DIN IN-5 → a16; DIN IN-4 → a20 |

Rails: the plan draws − outside and + inside on each side. If the board marks
them the other way round, follow the printed marks (+ red, − blue) and not the
position in the drawing.

Assembly order: sockets; the rail links (rows 1 and 2) and the chip pin
links; resistors, D1, C1 and C2; the DB9 and DIN wires. The chips last, after
the checks.

Checks before fitting the chips: with the multimeter, 5 V between the + and −
rails with the DB9 connected to the Next; continuity of each wire with its
row; no link between + and −. DIN numbering: the one on the SDS-50J drawing
(or moulded on the connector), not from memory.

## Parts list (per adapter)

| Part | Quantity | Note |
| --- | --- | --- |
| Female DB9 (to the Next's port) | 1 | TE 5-747905-5 in the prototype |
| 5-pin female DIN | 2 | OUT and IN |
| 74HCT125 (or 74HCT244 / 74HCT14) | 1 | output buffer |
| H11L1 | 1 | input optocoupler |
| 1N4148 | 1 | LED protection |
| 220 Ω resistors | 3 | two on OUT, one on IN |
| 470 Ω resistor | 1 | in series with pin 9 |
| 100 nF capacitors | 2 | decoupling |
| 14- and 8-pin DIP sockets | 1 + 1 | the H11L1 (6 pins) goes in the 8-pin one |
| Adafruit Perma-Proto board (half) | 1 | 1609 |
| Hammond 1591BSBK box | 1 | 112 × 62 × 31 mm outside |
| 4-wire cable | 15 cm | |

## To check when building the prototype

0. **Fit in the box:** that the Perma-Proto (82.5 × 53 mm) fits between the
   1591BSBK's screw bosses and that there is height left for the DINs. If it
   does not fit, the board is cut below row 25 (unused).
1. **Pin 5 current:** the expected draw is about 15 mA. Check whether the
   port has a fuse or a limit.
2. **Input edges:** with the analyser on pin 9, that the internal *pull-up*
   raises the level fast enough at 31250 baud. If not, add a *pull-up*
   resistor to a 3.3 V made in the adapter.
3. **Output:** a capture on the DIN OUT and a listening test with a real
   synthesiser.
4. **Input:** a MIDI keyboard on the DIN IN, read with the driver's `READ`
   (still without a client program that uses it).
5. **CTS_n (pin 6):** leave it unconnected, as in the tests.
6. **Pin 7 outside UART mode (the most important):** when the port goes back
   to joystick mode (`.golem output golem`, the driver released or the Next
   just switched on), what does pin 7 do? On the Next it is also the select
   line of the Mega Drive pads. If it toggles, the synth gets rubbish; if it
   stays high, nothing happens. Measure with the analyser in each NextZXOS
   joystick mode (Kempston, MD...) with the adapter fitted and a program that
   reads the joystick. On 2026-10-13, after going back to `golem`, the
   analyser saw no bytes, but it was not tested with a game reading MD pads.
   **Measured on 2026-10-15** (LA1010 in logic mode at 1 MHz, pin 7 of JOY 1,
   `REG 5` = 91 = `$5B`): outside UART mode pin 7 is high with **bursts of 4
   low pulses of 9 µs (period 18 µs) every ~2.3 ms**, the polling of the
   6-button Mega Drive pad. They are there at rest, after `.golem output left`
   (untouched), after `.golem output golem` and also with `REG 5,83`
   (supposedly Kempston). During `.golem note` (driver acquired, JOY 1 in UART
   mode) the line stays **flat high** apart from the MIDI bytes. A first look
   on a scale of seconds seemed “still”: one has to zoom in. A MIDI receiver
   that checks the start bit in the middle of the bit (16 µs) would reject the
   pulses, but not all do. Solution chosen: the driver leaves JOY 1 in UART
   mode while the output is `left`/`right`, not only while playing;
   `.golem output golem` gives it back to the joystick. Between switching on
   and the first `.golem output left` the bursts still come (recommend putting
   it in the autoexec).
   **Solved** in the driver (PR #101, ABI 0.3 revised) and checked on the
   Next on 2026-10-15: after `.golem output left` the line stays flat; after
   `.golem output golem` the pad works again in JOY 1. With the adapter built,
   repeat the capture on the DIN OUT.
8. **Joystick in JOY 2 with the output in JOY 1:** check that a Kempston game
   is controlled with the pad in the right port while JOY 1 is in UART mode
   (choose the mode of JOY 2 in the NextZXOS menu or with `REG 5`), and explain
   it in the guide.
7. **Input through the driver:** the 7→9 link test read the bytes; it is
   still to be decided how a program receives MIDI from a keyboard through
   this port (with the Golem, `lib/midiin` already does it).

## For the version for sale (does not block the prototype)

- A custom board with the two DINs soldered on it and the buffer in SMD
  (74AHCT1G125).
- A right-angle DB9 exiting to the left: the CONEC `165X13219X` hood when in
  stock, or a ready-made right-angle DB9 cable cut at one end.
- A fixed cable with a grommet, or a male DB9 on the box and a detachable
  cable: decide with the price of both options.
