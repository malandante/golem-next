# `GOLEM.DRV` transport ABI (experimental)

*Versión en español: [es/driver-api.md](es/driver-api.md).*

Status: working ABI 0.3 for M2/M7. Function numbers may change until M6. The
ID `$2D` is experimental only: NextZXOS has not assigned it, and it must not
be published as final.

Despite its historical name, this ABI carries generic MIDI 1.0 and does not
depend on Munt or the MT-32. Golem builds channel messages, SysEx and
administrative commands on top of `WRITE`; the resident part does not
interpret those bytes. See [golem-architecture.md](golem-architecture.md).

The call follows `M_DRVAPI`: `C=ID`, `B=function` and `DE` holds the length.
For dot commands the pointer goes in `HL`; for standard programs and NEX files
it goes in `IX`, and NextZXOS hands that value to the driver in `HL`. A
compiled client must preserve `IX` if its runtime uses it as a frame pointer.
Carry clear means success; carry set means an error, with its code in `A`.
`A=0` means an unsupported function, by the official convention.

| B | Operation | Input | Output |
|---:|---|---|---|
| 0 | QUERY | — | `BC="MT"`, `DE=$0003`, `L` capabilities, `H` the NextReg `$0B` value that `ACQUIRE` will write (0: the Accelerator header) |
| 1 | ACQUIRE | — | Takes the driver exclusively, sets the Pi UART to 31250 8N1 according to NextReg `$11`, writes NextReg `$0B` according to `SET_OUTPUT` and, only with output to the header, turns on the Pi's I²S input (NextReg `$A2=$D2`), which `RELEASE` leaves on |
| 2 | WRITE | `HL` visible buffer, `DE` length | `BC` accepted, `HL` advanced, `DE` remaining |
| 3 | STATUS | — | `C`: bit 0 acquired, bit 1 TX full, bit 2 TX empty, bit 3 RX has data. `B`: the UART status byte (port `$133B`) as read; always the Pi UART's |
| 4 | DRAIN_STATUS | — | `BC=$FFFF` if the TX FIFO is empty; `0` if not |
| 5 | RELEASE | — | Releases and restores the readable state |
| 6 | READ | `HL` visible destination, `DE` capacity | `BC` received, `HL` advanced, `DE` remaining |
| 7 | SET_OUTPUT | `E`: 0 Accelerator header (Golem), 1 left joystick port, 2 right | — ; `INVALID` if `E>2` |

`B` from `STATUS` (#17) is the raw UART status, with the bits of
[ports.txt](https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA/-/raw/master/cores/zxnext/ports.txt):
bit 7 the receive line is in *break* (low for 20 bits or more; it does not
happen with the Pi switched off: the line stays idle, checked on 2026-10-13),
bit 6 framing or parity error, bit 5 the next byte received came after an
error (framing or overflow), bit 3 RX almost full, bit 2 RX overflowed. Bits 6
and 2 are cleared when the status is read, and `WRITE`, `READ` and
`DRAIN_STATUS` read it too: `STATUS` only sees them if the error happened
since the last call. Bit 5 is not cleared that way: it marks the affected byte
until it is read. Constants `MT32_UART_RX_*` in `mt32_api.inc`.

`SET_OUTPUT` (#64) chooses where the Pi UART goes out from the next `ACQUIRE`
on, and it lasts while the driver is installed (it is 0 when installed). With
1 or 2, `ACQUIRE` writes NextReg `$0B` = `$A1` or `$B1` (joystick I/O mode,
UART on that port, the Pi UART): Tx goes out on pin 7 and Rx comes in on
pin 9. With 0 it writes `$0B=0`. With output to a joystick port it does not
touch `$A2`, because the sound comes from the external synthesiser. `RELEASE`
restores `$A0`, and `$A2` and `$0B` only with output to a joystick port. With
output to the header it leaves `$A2=$D2`, so the Pi's sound keeps coming in
between programs (a keyboard connected to the Pi sounds even when no program
uses the driver, #107). With output to a joystick port it leaves that port in
UART mode: outside that mode pin 7 carries the Mega Drive pad polling (bursts
of 4 low pulses of 9 µs every ~2.3 ms, measured on 2026-10-15), which an
external synthesiser could take for MIDI; in UART mode it stays idle, high.
While the output is on a joystick port, that port does not work as a
joystick. `.golem output left|right` applies the mode at once with an
`ACQUIRE` and a `RELEASE`, and `.golem output golem` removes the UART mode
(`$A1`/`$B1`) from `$0B`. A program that goes back to `SET_OUTPUT 0` on its
own must do the same. It may be called acquired or not; a change with the
session open applies to the next one. Capability `MT32_CAP_OUTPUT_SELECT`
(`$0004`).

## What the caller must do

- **ROM in MMU0/MMU1.** `RST $08` enters the NextZXOS ROM at `$0008`, so
  during the call `$0000-$3FFF` must hold the ROM: NextReg `$50` and `$51` at
  `$FF`. A program that uses those slots for data (a game may) must set them
  to `$FF` before the call and put its mapping back afterwards.
- **Pointer.** Dot command: `HL`. Standard program or NEX: `IX`; NextZXOS
  hands it to the driver in `HL`. The client saves and restores `IX` if its
  runtime uses it (ZX Basic, for example).
- **Buffers.** Between `$4000` and `$FFFF`, and visible with the mapping of
  the call. Below `$4000` the function returns `INVALID`. `WRITE` and `READ`
  stop before going past `$FFFF` to `$0000`.
- **Registers.** `AF`, `BC`, `DE` and `HL` are outputs. The resident part
  does not touch `IX`, `IY` or the alternate set. `MTSTATE` checks that
  `STATUS` keeps them across `M_DRVAPI`.
- **Interrupts.** The driver does not change `DI`/`EI` and installs no IM1
  routine. It must not be called from an interrupt routine: it is not
  reentrant, and an interrupt that changes `$153B` in the middle of a call is
  not guarded against.
- **Frame interrupt (#10).** NextZXOS serves `M_DRVAPI` with interrupts
  disabled, so a call that coincides with the frame interrupt loses it.
  Measured on a Next over HDMI (`MTFRAME`, 2026-10-05): the interrupt comes
  around line 247 at 50 Hz and 223 at 60 Hz, and a call blocks it for up to
  3–5 lines (`STATUS`) or 11 lines, about 0.7 ms (a 16-byte `WRITE`; 18 lines
  before the loops were shortened in #53), at 3.5 MHz; at 28 MHz, 1–2 lines.
  A client that synchronises with `HALT` or counts frames with the interrupt
  must make its calls just after the interrupt and finish them some 20 lines
  before the next one (with margin, before line 220 at 50 Hz or 200 at 60 Hz
  at 3.5 MHz). `.MT32` does not depend on the interrupt: it measures time
  with the raster.
- **UART.** Between calls, the client or someone else may select the ESP:
  each function selects the Pi again and leaves the selection as it found it.
- **NextRegs.** While acquired, the driver has changed `$A0` (UART to the
  Pi), `$0B` (output to a joystick port or none) and, with output to the
  header, `$A2` (the Pi's I²S). `RELEASE` restores them, together with the
  NextReg selector, except `$0B` with output to a joystick port, which stays
  in UART mode, and `$A2` with output to the header, which stays at `$D2`.

Version changes: [ABI_CHANGELOG.md](../ABI_CHANGELOG.md).

`WRITE`, `STATUS`, `DRAIN_STATUS` and `READ` select the Pi UART on entry and
restore the caller's selection on exit, without writing any divisor bits. So
another user of the UART (the ESP, for example) can change the selection
between calls without diverting the MIDI. The window inside a single call is
not guarded against interrupts that change `$153B`.

`WRITE` does not wait for room, does not keep the pointer and takes at most
16 bytes per call. The client keeps and retries only the part not accepted;
the `HL/DE` it returns point straight at that part. The buffer must start
between `$4000` and `$FFFF`; the call stops before wrapping to `$0000`.

`READ` has the same bounded behaviour: it copies at most 16 bytes already in
the RX FIFO and returns at once, `BC=0` included. It never reads the RX port
when the data-available bit is clear, so a real zero is never mistaken for an
empty FIFO. `HL/DE` describe the remaining part as in `WRITE`. The `QUERY`
capabilities are bit 0 partial write and bit 1 non-blocking RX. ACKs,
transactions and time-outs are the Golem client's business, not the
resident part's.


Current errors: `1=busy`, `2=not acquired`, `3=invalid parameter`.

`MTSTRESS` is the separate pressure client. With the CSpect plugin set to
report the FIFO full after the first byte, it requires a partial acceptance
and at least one call with `BC=0`, retries the same remaining part and checks
from a capture that the 20 bytes arrive once and in order.

`MTAPIERR` checks `BUSY`, `NOT_ACQUIRED`, `INVALID`, `STATUS` and acquiring
again; it only sends `F6` if every result matches. `MTNOID` checks the carry
of `M_DRVAPI` with no driver installed. `MTCOLLIDE` and the decoy
`COLLIDE.DRV` check that `.install` does not replace an earlier owner of the
experimental ID. The direct F4/F5 markers belong to the CSpect harness only,
not to the ABI.

`MTSTATE` checks that `STATUS` keeps IX/IY and the alternate registers, and
that the ACQUIRE/RELEASE cycle restores the NextReg selector, NextReg `$A0`,
MMU 4–7, the UART selection and frame format, and that `$A2` is `$D2` while
the driver is acquired and after `RELEASE`. Its exact oracle is `F3 01 F9`,
including the marker after uninstalling.

`MTDURATION` aligns 32 `WRITE` calls with the start of a raster line and
measures the most line crossings, recording the effective CPU speed too. The
CSpect runs gave these upper bounds:

| Frequency | CPU | 16 bytes | FIFO full |
| --- | --- | --- | --- |
| 50 Hz/312 lines | 3.5 MHz | 24 crossings; <1.603 ms | 17 crossings; <1.154 ms |
| 50 Hz/312 lines | 7 MHz | 12 crossings; <0.834 ms | 5 crossings; <0.385 ms |
| 50 Hz/312 lines | 14 MHz | 7 crossings; <0.513 ms | 2 crossings; <0.193 ms |
| 50 Hz/312 lines | 28 MHz | 4 crossings; <0.321 ms | 2 crossings; <0.193 ms |
| 60 Hz/262 lines | 3.5 MHz | 24 crossings; <1.591 ms | 17 crossings; <1.145 ms |
| 60 Hz/262 lines | 7 MHz | 12 crossings; <0.827 ms | 5 crossings; <0.382 ms |
| 60 Hz/262 lines | 14 MHz | 6 crossings; <0.446 ms | 2 crossings; <0.191 ms |
| 60 Hz/262 lines | 28 MHz | 4 crossings; <0.319 ms | 2 crossings; <0.191 ms |

They are 32 samples per path, speed and frequency, and limits of the
emulator, not of the hardware.

## What cannot be restored

The core lets the UART selection and frame format be read, but the low 14
bits of the baud divisor are written through the RX port and cannot be read
back. `RELEASE` restores NextReg `$A0`, the UART selection, the frame format
and the NextReg selector, but leaves the Pi UART divisor at 31250. For that
31250 to stay consistent, `RELEASE` writes no divisor bits at all: neither
the low 14 nor the high 3 of the selection port. The ESP's divisor is never
touched. With output to the header, `$A2` stays at `$D2` on release: the Pi's
sound (a reverb tail, a keyboard connected to it) can still be heard through
the Next. Until there is external arbitration, no client may assume a full
restore of an unknown earlier baud rate.

Reference: [DriverIDs.txt](https://gitlab.com/thesmog358/tbblue/-/blob/master/docs/nextzxos/DriverIDs.txt)
in the `tbblue` repository, the manual `NextZXOS_and_esxDOS_APIs.pdf` and the
driver examples in the official `tbblue` repository. The table does not
reserve a MIDI class yet; the ID must be requested from the maintainer named
there before M6.
