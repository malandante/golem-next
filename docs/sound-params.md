# The Golem's sound-parameter protocol

*Versión en español: [es/sound-params.md](es/sound-params.md).*

Status: **specification, 2026-11-03; decisions closed on 2026-11-04**, except
the speed of the OPL3 registers and the wait marks, which wait for the DRO
captures (6.2.4). Implemented in `golemd` 0.3.0 (golem-linux, 2026-11-04):
`GET_INFO`, `PARAM_WRITE`/`PARAM_READ` in areas 01, 02 and 10 (sections 00
and 03), `BLOB` with WOPL/WOPLX banks and the working bank. The firmware has
nothing yet. It extends the Golem control protocol v1
([mt32-pi-control.md](mt32-pi-control.md)) without changing anything that
already exists. What is still open is marked **[open]**.

Aim: one set of messages to read and write the sound parameters of each of
the Golem's engines. Next games, an editor (on the Next or in the browser with
Web MIDI) and music programs on the PC use it, over any transport: the
Next's UART with `GOLEM.DRV`, USB MIDI or network MIDI. It is the same
protocol in the firmware (the mt32-pi fork on Circle) and in `golemd` (Alpine
Linux).

Musicians get full control: Roland's native map on the MT-32, the registers
and every instrument parameter on the OPL3, and what FluidSynth offers in
General MIDI.

## 1. What already exists

Everything in this section is in the firmware golem-1.2.0 (released) and,
unless stated, the same in golem-1.3 and in `golemd`.

### 1.1 Transport on the Next: `GOLEM.DRV`, ABI 0.3

`M_DRVAPI` functions ([driver-api.md](driver-api.md)): `QUERY` (0),
`ACQUIRE` (1), `WRITE` (2), `STATUS` (3), `DRAIN_STATUS` (4), `RELEASE` (5),
`READ` (6) and `SET_OUTPUT` (7). `WRITE` and `READ` move at most 16 bytes per
call and do not wait. The UART runs at 31250 baud, 8N1, about 3125 bytes/s
each way. The driver does not interpret the bytes: the protocol is the
client's business. Its resident part takes 510 of the 512 possible bytes
(measured on 2026-10-15). The `.GOLEM` command took 8020 of 8192 then; it now
loads part of itself into its work bank (architecture.md).

`STATUS` (driver function 3) is the UART's state. It must not be confused
with `GET_STATUS`, the Golem command (1.3).

### 1.2 mt32-pi's original SysEx messages

`F0 7D 00 F7` (reboot), `F0 7D 01 xx F7` (ROM set), `F0 7D 02 xx F7`
(SoundFont), `F0 7D 03 xx F7` (engine), `F0 7D 04 xx F7` (MT-32 reversed
stereo). No reply. They are kept.

### 1.3 Golem control protocol v1

```text
request:  F0 7D 47 4C 4D 01 tt cc [data] F7
reply:    F0 7D 47 4C 4D 01 tt rr cc [data] F7
```

`7D` is the manufacturer ID, `47 4C 4D` the signature `GLM`, `01` the
version, `tt` the transaction (0–127), `cc` the command and `rr` the kind of
reply. No checksum.

| Command | Value | Data | Since |
| --- | ---: | --- | --- |
| `GET_STATUS` | `00` | — | 1.0 |
| `SET_SYNTH` | `01` | `00` MT-32, `01` FluidSynth, `02` OPL3 | 1.0 (OPL3: 1.2) |
| `SET_ROM` | `02` | `00` old, `01` new, `02` CM-32L | 1.0 |
| `SET_SOUNDFONT` | `03` | 14-bit index, low and high | 1.0 |
| `SET_USB_OUT` | `04` | `00` off, `01` on, `02` bridge, `7F` query | 1.1 |
| `SET_PARAM` | `05` | parameter, value (`7F` query) | 1.1 |
| `SAVE` | `06` | `00` write `golem.cfg`, `01` delete it | 1.1 |

Replies: `ACCEPTED` (`40`), `READY` (`41`), `ERROR` (`42`), `STATUS`
(`43`). Errors: `01` malformed, `02` version, `03` unknown command, `04`
parameter, `05` not available, `06` operation failed.

`SET_PARAM` parameters: `00` volume (0–100), `01` fx, `02` channels, `03`
thru, `04` keys, `05` OPL3 bank (0–127), `06` loud, `07` patch of the active
engine (DX7 program 0–127, drum kit, otherwise MiniSynth patch 0–47) and `08` DX7
cartridge (0–127), both firmware golem-1.5.0.

`STATUS` carries seven bytes: capabilities (14 bits, bits 0–6 used), engines
available (bit 0 MT-32, 1 FluidSynth, 2 OPL3, 3 MiniSynth, 4 DX7, 5 drums), active engine, ROM set and
SoundFont index (14 bits).

### 1.4 Routing

- **The Next's UART.** Golem and mt32-pi SysEx messages are consumed. Other
  SysEx messages (Roland, GM, GS, XG) go to the active engine and, with
  `usb_out` `on` or `bridge`, also to the USB MIDI devices. In `bridge` the
  engine does not get them.
- **USB MIDI and Pisound.** They have their own parser and always go to the
  engine. With `thru` they go out again by USB, and with `keys` they also go
  to the Next (without real-time bytes). Golem requests arriving this way
  **are ignored**. All the USB sources and the Pisound share one buffer: the
  firmware does not know which one each message came from.
- **Network (RTP-MIDI and UDP, firmware only).** It comes in through **the
  same parser as the Next's UART** (`OnAppleMIDIDataReceived` and
  `OnUDPMIDIDataReceived` call `ParseMIDIBytes`). A Golem request from the
  network is served as if it came from the Next, and **the reply goes out by
  the UART, to the Next**, not to the network.
- Golem replies always go out by the Next's UART.

### 1.5 What the released 1.2 forces us to keep

- The `STATUS` frame is exactly 17 bytes long: the 1.2 client refuses any
  other length (`golem_client.s`). Its contents cannot grow.
- The client uses all 128 transactions (`inc a; and $7f`). There is no free
  `tt` value for special uses.
- The client keeps reply frames of up to 20 bytes (`GOLEM_RX_FRAME_MAX`). It
  only gets replies to what it asks, so the new long frames never reach it.
- The firmware replies with at most 8 bytes of data (`GolemMaxPayload`).
  Dumps need that limit raised.
- The firmware's MIDI parser and `golemd`'s keep SysEx messages of up to
  1000 bytes.

### 1.6 The MT-32 in Munt: what can be read (checked in the code)

Munt 2.7.0 (`munt_2_7_0`, the firmware's submodule and `golemd`'s version):

- **DT1 (`12`) works**: Munt writes to its memory with Roland's map.
- **RQ1 (`11`) gets no answer.** Munt checks the checksum and calls
  `Synth::readSysex()`, whose body is `// NYI`. Munt's main branch is the same
  today. An RQ1 request gets nothing back.
- Munt does offer `Synth::readMemory(addr, len, data)`. It reads the zones
  that have real memory: temporary patch and rhythm, temporary timbre, patch
  memory, timbre memory and system. It **does not read** the display
  (`20 00 00`) or the reset (`7F 00 00`): there it returns `FF` and the zone
  type.
- **An oddity of the timbre memory:** when writing to `08 00 00`, Munt adds
  128 to the timbre number (the first 128 are the ROM's presets A and B). It
  does not add it when reading: `readMemory` at `08 00 00` returns the ROM's
  timbre A1, not the memory one. To read memory timbre *n* one must read at
  Munt's address `0A 00 00` + *n* × `02 00`.

So the Golem has to answer RQ1 by itself, with `readMemory`, and build the
DT1 reply (section 5).

### 1.7 State of the OPL3 engine

- libADLMIDI v1.6.2.1, the same in the firmware (submodule `99c5e03`) and in
  `golemd`. Nuked emulator (the default) or DOSBox, 1 chip by default (1–4 in
  `golemd`), *soft panning* on.
- Banks: the 79 built in (0–78; 72, DMXOPL3, by default) and then the `.wopl`
  files in `SD:opl3/`, up to 128 in all. Changing bank creates a new player,
  as a GM System On (`F0 7E 7F 09 01 F7`) does, so that nothing of the
  previous one is left.
- Other SysEx messages go to `adl_rt_systemExclusive` (GS/XG resets, master
  volume).
- There is **no** instrument editing or register access from MIDI.
- libADLMIDI already has what both need:
  - `adl_getInstrument`/`adl_setInstrument` on the dynamic banks.
  - `adl_rt_rawOPL3(chip, reg, value)` writes registers `000`–`1FF` straight
    to the chip.
  - `adl_reserveChipChannels` keeps chip channels away from MIDI (there are
    23 per chip, counting the 5 rhythm ones).
  - libADLMIDI always puts the chips in OPL3 mode. An OPL2 stream has to set
    bits `30` of `C0`–`C8` to 1. The function that does it is not public, so
    the Golem will do it.
- Writes apply from the next render. Each render block is 256 samples
  (`chunk_size` in the firmware, `period_frames` in `golemd`), about 5.3 ms
  at 48 kHz.

### 1.8 FluidSynth

FluidSynth 2.3.1 in the firmware and the system's in `golemd`. It handles the
standard CCs, the *pitch bend* and tuning RPNs, the SoundFont 2.01 NRPNs (MSB
120, generator offsets; checked in the firmware's version), GM/GS/XG resets
and MIDI tuning (MTS). The Golem's effects are in each SoundFont's `.cfg`
profile and in `[fluidsynth]` (reverb: room, damping, width, level; chorus:
voices, level, speed, depth).

## 2. Principles

1. **v1 is extended, not replaced.** Same frame and same version (`01`). The
   new commands go from `07` on. An old firmware answers `ERROR 03` and the
   client knows it does not have them. No existing command, reply or length
   changes.
2. **The native map where there is one.** The MT-32 uses Roland's addresses,
   by RQ1/DT1 directly and also inside the Golem protocol. OPL3 banks use
   WOPL, the format the engine already reads.
3. **One way to write each setting.** What already has a command
   (`SET_SYNTH`, `SET_ROM`, `SET_SOUNDFONT`, `SET_USB_OUT`, `SET_PARAM`) is
   written with it. The new map reads it, and for `SET_PARAM` it is the same
   address (8.1).
4. **No waiting on the Next.** Everything fits in 16-byte `WRITE`s and
   `READ`s and in a library pumped once per frame, as GSEQ is.
5. **The same through any port.** The reply goes back through the port of
   the request.

## 3. Message format

### 3.1 Header

```text
F0 <ID> 47 4C 4D 01 tt cc flags [body] cs F7
```

- `<ID>`: `7D`, as until now (decided on 2026-11-03). The signature `GLM`
  sets it apart from other uses of `7D`. If one day there were a 3-byte ID
  of our own (`00 xx yy`), everything after it would be identical, and the
  Golem would accept both and reply with the one of the request.
- `47 4C 4D 01 tt cc`: as in v1.
- `flags` (new, the first data byte of commands `07` on):
  - bit 0 = 1: confirm with `READY` on success. At 0, success gets no
    reply. It only applies to writes (`PARAM_WRITE`, `OPL3_REG`,
    `BLOB DATA`): commands that return data or take time always reply.
    Errors are always replied to, at most one per message.
  - bits 1–6: reserved, 0. An unknown bit set to 1 gives `ERROR 04`.
- `cs`: checksum of the new commands (3.3). Commands `00`–`06` still have no
  checksum.

### 3.2 Addresses

An **area** (1 byte) and a 21-bit **address** in three 7-bit bytes, most
significant first (`a2 a1 a0`), as Roland does. The data are 7-bit bytes.
Lengths are 14 bits (low, high, like v1's SoundFont index).

| Area | Contents | Section |
| ---: | --- | --- |
| `00` | MT-32: memory with Roland's map | 5 |
| `01` | OPL3: instruments | 6.3 |
| `02` | OPL3: bank directory and header | 6.4 |
| `03` | OPL3: registers (a copy of what was written) | 6.2 |
| `04` | MT-32: ROM timbres, read-only | 5.4 |
| `10` | Golem settings: general, MT-32, FluidSynth, OPL3 | 8 and 9 |

### 3.3 Checksum

Roland's: the sum of all the bytes from `flags` to the last data byte, plus
`cs`, is a multiple of 128.

```text
cs = (128 − (sum mod 128)) mod 128
```

If it does not add up: `ERROR 07` and nothing is applied.

### 3.4 Encoding values

- 0–127: one byte.
- More than 7 bits: two bytes, low and high (14 bits).
- Signed: offset, 64 = 0 (one byte) or 8192 = 0 (two bytes).
- 8-bit bytes (files, registers in bulk): 7 in 8. Each group of up to 7
  bytes is preceded by a byte with their high bits (bit *i* = bit 7 of byte
  *i* of the group), followed by the 7 bytes with bit 7 at 0. The last group
  may be shorter.

### 3.5 Replies

New replies, besides the four of v1:

| Reply | Value | Data |
| --- | ---: | --- |
| `INFO` | `44` | information page (4.1) |
| `DATA` | `45` | area, address, data, `cs` |
| `CHANGED` | `46` | reserved for `NOTIFY` (a later version) |

- Fast commands (`PARAM_WRITE`, `PARAM_READ`, `OPL3_REG`,
  `BLOB DATA`/`READ`, `GET_INFO`) **do not send `ACCEPTED`**: they reply
  `READY`, `DATA`, `INFO` or `ERROR` directly. Slow ones (`BLOB END`, `SLOT`,
  `OPL3_SESSION`) follow v1's rule: `ACCEPTED` and then `READY` or `ERROR`.
  The rule goes by command number and is fixed (decided on 2026-11-03).
  Commands `00`–`06` do not change.
- `ERROR` for the new commands carries a code and a detail: the position of
  the first byte refused within the data, in 14 bits (`3FFF`: no detail).
  Commands `00`–`06` keep one byte.

New errors:

| Code | Meaning |
| ---: | --- |
| `07` | wrong checksum |
| `08` | unknown, read-only or unreadable address |
| `09` | message or length too large |
| `0A` | busy: another port or session has the resource |
| `0B` | sequence: a `BLOB` chunk out of order, or a size that does not add up |

### 3.6 Sizes

- Data per `PARAM_WRITE`, per `DATA` and per `BLOB` chunk (decoded): up to
  256 bytes, like Roland's DT1 messages. A whole frame fits easily in the
  parser's 1000 bytes.
- `GET_INFO` gives each Golem's real maximum. A client with little memory
  asks for smaller chunks.

### 3.7 Reply port (a change from 1.2)

The Golem accepts Golem and RQ1 requests through **any** port (the UART, each
USB device, each network session) and replies **through the same one**.
Nothing changes for the Next: it is still answered through the UART. Replies
to other ports are not sent to the Next even with `keys` on. Golem requests
received by USB are still not forwarded to the Next.

For that the firmware has to keep the sources apart: today the network
shares the UART's parser and the USB devices share a buffer (1.4).

## 4. New commands

| Command | Value | Body (after `flags`) | Reply |
| --- | ---: | --- | --- |
| `GET_INFO` | `07` | page | `INFO` |
| `PARAM_WRITE` | `08` | area, `a2 a1 a0`, data | `READY` (if asked) |
| `PARAM_READ` | `09` | area, `a2 a1 a0`, length (14 bits) | `DATA` |
| `OPL3_REG` | `0A` | packed writes | `READY` (if asked) |
| `OPL3_SESSION` | `0B` | open or close register access | `ACCEPTED`, `READY` |
| `BLOB` | `0C` | upload or download a file (bank, profile, dump) | depends on the operation |
| `SLOT` | `0D` | save, recall, list or delete on the Pi's SD card | `ACCEPTED`, `READY` |
| `NOTIFY` | `0E` | reserved: subscribe to changes (a later version) | — |

They all carry `flags` at the start and `cs` at the end. `GET_STATUS` gains
**capability bit 7**: “has `GET_INFO`”. It is the only change to `STATUS`,
and its length does not change.

### 4.1 `GET_INFO`

Body: page number. `INFO` reply: page, data, `cs`.

Page `00`:

| Byte | Contents |
| ---: | --- |
| 0–1 | protocol revision: major `1`, minor `1` (this specification) |
| 2 | platform: `00` Circle firmware, `01` `golemd` on Linux |
| 3–5 | version of the firmware or of `golemd`: major, minor, patch |
| 6 | engines present (bits as in `STATUS`) |
| 7–8 | features (14 bits): 0 parameter areas, 1 MT-32 RQ1, 2 OPL3 instruments, 3 OPL3 registers, 4 WOPL upload, 5 WOPL download, 6 slots, 7 `NOTIFY`, 8 reserved (own ID), 9 ROM timbres |
| 9–10 | largest incoming SysEx, in bytes (14 bits) |
| 11–12 | most data per message (14 bits); 256 |
| 13 | unconfirmed `BLOB` chunks it accepts (window) |
| 14 | OPL3 chips |
| 15 | 4-operator channels |
| 16 | slots per engine |
| 17–18 | number of SoundFonts (14 bits) |
| 19 | number of OPL3 banks |

Page `01`: name and version in ASCII (`golem-1.4.0`, `golemd 0.3.0`). A page
that does not exist gives `ERROR 04`.

### 4.2 `PARAM_WRITE`

Writes 1 to 256 consecutive bytes of an area, like a DT1. The Golem checks
the whole message before applying it:

- Unknown or read-only area or address: `ERROR 08`. Nothing is applied.
- A value out of range: `ERROR 04`, with its position. Nothing is applied.
- The exception, area `00` (MT-32): values are clipped as Munt (and the real
  MT-32) does with its table of maximums, with no error.

### 4.3 `PARAM_READ` and `DATA`

Asks for 1 to 256 bytes. `DATA` returns the area, the address, the bytes and
`cs`. If anything in the range cannot be read: `ERROR 08`. To read more, more
requests: the client drives the reading, so the Golem never sends more than
the client can take.

### 4.4 `BLOB`

Whole files of 8-bit bytes, packed 7 in 8. Body: operation and its data.

| Op. | Name | Data | Reply |
| ---: | --- | --- | --- |
| `00` | `BEGIN` | type, destination, size (21 bits) | `READY` with `00` |
| `01` | `DATA` | sequence (14 bits), packed data (up to 256 decoded) | `READY` with `01` and the sequence (if asked) |
| `02` | `END` | — | `ACCEPTED`, then `READY` with `02`, or `ERROR`, on applying it |
| `03` | `ABORT` | — | `READY` with `03` |
| `04` | `READ` | type, source, position (21 bits), length (14 bits, up to 256) | `DATA`: `04`, position, packed bytes, `cs`. With length 0: `04`, total size (21 bits), `cs` |

Types: `01` OPL3 bank, WOPL or WOPLX, `02` reserved (a single OPL3
instrument), `03` FluidSynth effects profile (`.cfg` text), `04` MT-32 dump
(`.SYX`, DT1 messages one after another). Destination or source: `00` the
working one (what is playing), `01`–`7F` slot *n* (4.6).

A read that starts at position 0 (or asks for the size) takes a fresh copy of
the file; the following ones read from that copy, so that a long read sees a
consistent file even if something changes meanwhile.

There is one open `BLOB` per port. While it lasts, the port can still send
MIDI. Chunks go in order. The client may send ahead as many unconfirmed ones
as the window of `GET_INFO` says.

### 4.5 `OPL3_REG` and `OPL3_SESSION`

In 6.2.

### 4.6 `SLOT`

Sound content saved on the Pi's SD card, in the Golem's data folder
(`golem/slots/<engine>/NNN.<ext>`). It is separate from `SAVE`, which saves
settings in `golem.cfg`.

Body: operation (`00` save, `01` recall, `02` name, `03` delete), engine
(`00` MT-32, `01` FluidSynth, `02` OPL3), slot (1–127) and, when saving, a
name (up to 16 ASCII characters).

| Engine | What is saved | File |
| --- | --- | --- |
| MT-32 | patch memory, timbre memory, rhythm setup and system | `.syx` (DT1) |
| OPL3 | the working bank | `.wopl` |
| FluidSynth | the effects profile of the active SoundFont | `.cfg` |

Recalling an MT-32 slot sends its DT1 messages to Munt. An OPL3 one becomes
the working bank. `02` without a name returns the name in the `READY`, or
`ERROR 05` if the slot is empty.

A game must not depend on slots: each Golem's are different. It carries its
bank on its own SD card and uploads it (section 7).

## 5. MT-32

### 5.1 Native RQ1 and DT1

The Golem answers Roland's RQ1 requests as an MT-32 does, so that the MT-32
editors and librarians that already exist work:

```text
request: F0 41 10 16 11 a2 a1 a0 s2 s1 s0 cs F7
reply:   F0 41 10 16 12 a2 a1 a0 data… cs F7
```

- Only with the MT-32 as the active engine. With another engine, the RQ1
  goes to that engine as today (and gets no reply).
- Device `10` (unit 17). Reads with channel-relative addresses (device equal
  to the channel) are not answered (decided on 2026-11-04): writes like that
  still work, because Munt does them.
- It returns only the valid part of the range asked for, cut at the end of
  its zone, as Roland's manual says (“only the valid data”).
- In DT1 messages of up to 256 data bytes, more than 20 ms apart, as the
  MT-32's MIDI implementation asks for long DT1 messages.
- Unreadable zones or addresses outside the map: no reply.
- The Golem implements it with `readMemory`, without changing Munt. It can
  be offered to Munt later.
- With `usb_out` at `bridge`, the RQ1 goes out by USB and the Golem does not
  answer: the external synth is the one playing. With `on` both answer (the
  external one, through its USB port).

### 5.2 The same map in the Golem protocol

Area `00` is the MT-32's memory with Roland's addresses as they are.
`PARAM_WRITE` in area `00` is the same as a DT1 and `PARAM_READ` as an RQ1,
but with confirmation, errors and transactions. There is no other map. It
works even when the MT-32 is not the active engine, to prepare its sounds
before switching. Without ROMs: `ERROR 05`.

### 5.3 What can be read and written

Munt 2.7.0's addresses (the MT-32's; the CM-32L and LAPC-I use the same with
more rhythm timbres):

| From | To | Contents | Read | Write |
| --- | --- | --- | --- | --- |
| `03 00 00` | `03 01 0F` | temporary patch: parts 1–8 and rhythm, 9 × 16 bytes | yes | yes |
| `03 01 10` | `03 03 63` | temporary rhythm setup, 85 keys × 4 bytes | yes | yes |
| `04 00 00` | `04 0F 2F` | temporary timbre, parts 1–8, 8 × 246 bytes (step `01 76`) | yes | yes |
| `05 00 00` | `05 07 7F` | patch memory 1–128, 8 bytes each | yes | yes |
| `08 00 00` | `08 7F 7F` | timbre memory 1–64, 256 bytes each (step `02 00`) | yes (1.6) | yes |
| `10 00 00` | `10 00 16` | system: tuning, reverb, partial reserves, MIDI channels, master volume (23 bytes) | yes | yes |
| `20 00 00` | — | display: text on the screen | no | yes |
| `7F 00 00` | — | reset of all parameters | no | yes |

Notes:

- Reading the timbre memory needs the correction of 1.6.
- The Golem's own writes to the MT-32 (volume, channels after a reset) do
  not change with this.
- The Golem's settings for the MT-32 engine (ROM set, gains, *resampler*)
  are not in Roland's map but in area `10` (section 8).

### 5.4 ROM timbres

Decided on 2026-11-04. Munt keeps the presets A1–B64 and the rhythm timbres
of the ROM, and `readMemory` reads them. Area `04`, read-only, lets an editor
copy a preset to memory and change it: timbre *n* (0–191: A1–B64 and then
the rhythm ones) at *n* × `02 00`, 256 bytes each, in the same format as the
timbre memory. They come from the user's own ROM, on their own device. On a
real MT-32 they cannot be read: it is a Golem extension, outside Roland's
map.

### 5.5 Status (2026-11-08)

Done in the firmware (the fork's PR #15) and in `golemd` 0.4.1+, with the same
code (`golem/mt32mem`, which only knows the map, Munt's oddities and the
message formats):

- **Areas `00` and `04`**, with the table of 5.3 and the correction of 1.6.
  A write is a DT1 to unit 17, in order with the music, and takes the same
  path as a song's DT1 (the channels and volume the Golem keeps still hold).
  A read first applies whatever is in Munt's queue, to see the earlier
  writes: notes that were queued sound up to one audio period early. A range
  may cross neighbouring zones (temporary patch and rhythm); a byte outside
  the map gives `ERROR 08` with its position and nothing is written.
- **Native RQ1** from the Next (UART), with the MT-32 as the active engine
  and `usb_out` other than `bridge`: DT1 messages of up to 256 bytes, only
  the valid part, cut at the end of its zone, one after another with the time
  each takes to go out plus 20 ms. In the firmware they go out from the main
  task; in `golemd`, from a thread of their own, so the Next's MIDI keeps
  being read meanwhile. **[open]** answering RQ1 that comes by USB or the
  network (3.7); today it is not answered.
- **Area `10`, section `01`** (8.2). *Resampler* `0` (none) is only accepted
  if the output is at 32 kHz; otherwise `ERROR 04`. Like the OPL3 ones,
  `SAVE` does not keep these settings yet.
- **`BLOB` type `04`**: the dump is 71 DT1 messages to unit 17, in this
  order: the timbre memory (64 messages of 246 bytes, at `08 nn 00`), the
  patch memory (4 of 256), the rhythm setup (256 and 84) and the system (23):
  17 841 bytes. When one is uploaded, it is checked whole (checksum, unit,
  model, everything inside the map) before anything is sent; a failure gives
  `ERROR 04` (format) or `08` (outside the map).
- `GET_INFO` sets features 1 (RQ1) and 9 (ROM timbres) when there are ROMs.
- Tested on the PC against a model of Munt's memory built with its rules
  (zones that cut the read, a DT1 that goes on into the next zone, the timbre
  memory moved 128 timbres when writing). Without ROMs in CI, only `ERROR 05`
  is checked on a real `golemd`. **It still has to be tested with ROMs.**
- On the Next, `.gparam get 00 …`/`set 00 …` read and write area `00`, and
  `.gparam save mt32 FILE` / `put mt32 FILE` download and upload the dump.

## 6. OPL3

### 6.1 Two levels

- **Instrument:** the game or the musician uploads a bank (or a few
  instruments) and plays with MIDI notes. It is what is needed nearly always,
  and the cheapest on the cable: a note is 3 bytes.
- **Registers:** for games that program the chip by hand (code ported from
  the PC, effects made register by register). It costs much more bandwidth
  (6.2.4).

The instrument and bank areas (01 and 02) work whenever the OPL3 engine
exists, to prepare the sounds before switching to it. The registers (session
and `OPL3_REG`) need the OPL3 as the active engine (`SET_SYNTH 02`);
otherwise `ERROR 05`. Two engines at once (MT-32 and OPL3, for example) is
left for later, with no clear use case yet (decided on 2026-11-03). The case
that is in sight is the **PCM sampler in the Golem** (ideas, “PCM on the
Golem”): it plays together with the active engine, so it needs the same
mixing of two sources. When it is designed, the rule “the OPL3 has to be the
active engine” may change without touching the addresses of this
specification.

### 6.2 Registers

#### 6.2.1 Session

`OPL3_SESSION`, body:

```text
op (00 open, 01 close), chip (0–3), mode, compatibility, channel mask (4 bytes)
```

- Mode `00` shared: MIDI keeps playing on the channels not reserved. Only
  operator and channel registers of the reserved channels are accepted.
- Mode `01` exclusive: the whole chip for the session. The global registers
  (`01`, `08`, `BD`, `104`, `105`) are accepted too. MIDI to the OPL3 is
  ignored while it lasts.
- Compatibility `00` OPL3, `01` OPL2: the Golem sets bits `30` of writes to
  `C0`–`C8` to 1 (without them the channel does not sound in OPL3 mode),
  ignores the high bank registers (`100`–`1FF`) and ignores `105`.
- Mask: 23 bits (channels 0–17 and the 5 rhythm ones, 18–22), 4 bytes of 7
  bits, the lowest first. `READY` returns the mask granted.
- There is one session per chip. One port opens it and only that port
  writes. Another port gets `ERROR 0A`.
- On closing (or if the port closes, or with GM System On or a bank change),
  the Golem stops the notes on the reserved channels and gives them back to
  MIDI.
- Timers (`02`–`04`): ignored. **The status register cannot be read**, so
  AdLib detection by timer does not work: the game detects the Golem with
  `GET_INFO`.

#### 6.2.2 `OPL3_REG`

Body: `n` writes of 3 bytes, in order.

```text
b0 = register, bits 0–6
b1 = bits 0–1: register, bits 7–8 (bit 8 = high bank)
     bit 2: value, bit 7
     bits 3–4: chip (0–3)
     bit 5: 0 (reserved: wait mark, [open])
     bit 6: 0
b2 = value, bits 0–6
```

The writes of one message are applied together before the next render, in
the order they arrive. The time resolution is one render block (~5.3 ms)
plus the transmission time. **[open]** wait marks inside the message (bit 5)
to spread writes in time with sample precision, at the cost of latency. It is
decided with the DRO captures of 6.2.4, which keep the moment of each write.

A refused write (a channel not reserved, a global register in shared mode)
is dropped. The others are applied, and if confirmation was asked for, the
`ERROR 08` carries the position of the first one refused.

#### 6.2.3 Area `03`: copy of the registers

Address `cc rh rl`: chip, bits 7–8 of the register and bits 0–6. Each
register takes **two** data bytes (bits 0–6 and bit 7), and the length counts
bytes. `PARAM_READ` returns what the session last wrote, not the chip's
state: libADLMIDI does not read registers, and those MIDI writes are not
copied. `PARAM_WRITE` in area `03` is the same as `OPL3_REG`, with the same
session rules.

#### 6.2.4 Bandwidth

At 31250 baud there is room for 3125 bytes/s: 62.5 per frame at 50 Hz and 52
at 60 Hz. An `OPL3_REG` frame is 11 + 3·*n* bytes long with the ID `7D`
(13 + 3·*n* with a 3-byte ID).

| Sending | Writes per second, the whole cable |
| --- | ---: |
| one write per message (14 bytes) | 223 |
| one message per frame at 50 Hz (17 writes, 62 bytes) | 850 |
| one message per frame at 60 Hz (13 writes) | 780 |
| messages of 64 writes (203 bytes) | 985 |

That is with no music on the same cable. A 62-byte frame takes 19.8 ms to go
through. How many writes per second a real game makes has to be measured
(**[open]**, with DOSBox DRO captures of the games of interest): an AdLib
music driver can peak far above these figures, above all when starting
chords.

What the Next library (section 10) has to do for it to fit:

- Keep a copy of the 512 registers of each chip and not send those that do
  not change.
- Put a frame's writes together in a single message.
- **Not merge** two writes to `B0`–`B8` (or `1B0`–`1B8`) that change the
  *key-on* bit within the same frame: an off followed by an on is a new
  attack, and keeping only the last value would lose it. The same with the
  rhythm bits of `BD`.

Decided on 2026-11-03: for now 31250 baud with these techniques, and measure
with DRO captures before choosing anything else. The options for later: raise
the UART above 31250 (both UARTs have divisors for much more; the cable and
the levels at that speed are still to be tested; the joystick output would
stay at 31250 for MIDI synths) or use SPI with the Golem Link v0.2.

### 6.3 Area `01`: instruments

Address `bb pp oo`:

- `bb`: bank. `00`–`3F` are the melodic banks and `40`–`7F` the percussion
  ones, in the order of the working bank (area `02`): that of the WOPL file
  or, in a built-in bank, by number (MSB and LSB), so `00` is General MIDI.
- The address is linear: reading or writing more than 128 bytes goes on into
  the next program.
- `pp`: program (melodic) or note (percussion), 0–127.
- `oo`: position within the instrument, `00`–`7F`.

Each instrument takes 128 bytes, one per parameter, with the fields of WOPL
version 3 decoded:

| Pos. | Parameter | Values | WOPL field |
| ---: | --- | --- | --- |
| `00` | voice mode | 0 2 operators, 1 4 operators, 2 pseudo-4 (two 2-op voices) | `inst_flags` bits 0–1 |
| `01` | blank (no sound) | 0/1 | `inst_flags` bit 2 |
| `02` | rhythm mode percussion | 0 no, 1 bass drum, 2 snare, 3 tom, 4 cymbal, 5 hi-hat | `inst_flags` bits 3–5 |
| `03` | fixed note | 0/1 | `inst_flags` bit 6 |
| `04` | percussion note / fixed note | 0–127 | `percussion_key_number` |
| `05` | note offset, voice 1 | semitones, 64 = 0 | `note_offset1` |
| `06` | note offset, voice 2 | semitones, 64 = 0 | `note_offset2` |
| `07` | velocity offset | 64 = 0 | `midi_velocity_offset` |
| `08` | voice 2 detune (pseudo-4) | 64 = 0, DMX units | `second_voice_detune` |
| `09` | *feedback*, pair 1 | 0–7 | `fb_conn1_C0` bits 1–3 |
| `0A` | connection, pair 1 | 0 FM, 1 AM | `fb_conn1_C0` bit 0 |
| `0B` | *feedback*, pair 2 | 0–7 | `fb_conn2_C0` bits 1–3 |
| `0C` | connection, pair 2 | 0 FM, 1 AM | `fb_conn2_C0` bit 0 |
| `0D`–`0E` | delay with the key down | ms, 14 bits | `delay_on_ms` |
| `0F`–`10` | delay after release | ms, 14 bits | `delay_off_ms` |
| `11` | fine tuning, voice 1 (WOPLX, phase 2) | cents, 64 = 0 | extension |
| `12` | fine tuning, voice 2 (WOPLX, phase 2) | cents, 64 = 0 | extension |
| `13` | velocity curve (WOPLX, phase 2) | 0 the bank's, 1–127 Golem curves | extension |
| `14`–`1F` | reserved | 0 | — |
| `20`–`2F` | operator 1: carrier of voice 1 | operator block | `operators[0]` |
| `30`–`3F` | operator 2: modulator of voice 1 | | `operators[1]` |
| `40`–`4F` | operator 3: carrier of voice 2 | | `operators[2]` |
| `50`–`5F` | operator 4: modulator of voice 2 | | `operators[3]` |
| `60`–`7F` | name | 32 ASCII characters, 0 at the end | `inst_name` |

The order of the operators is WOPL's (carrier, then modulator), checked in
libADLMIDI's conversion (`adlmidi_cvt.hpp`).

Operator block:

| Pos. | Parameter | Values | Register |
| ---: | --- | --- | --- |
| +0 | tremolo (AM) | 0/1 | `20` bit 7 |
| +1 | vibrato | 0/1 | `20` bit 6 |
| +2 | envelope type (sustained) | 0/1 | `20` bit 5 |
| +3 | KSR | 0/1 | `20` bit 4 |
| +4 | multiplier | 0–15 | `20` bits 0–3 |
| +5 | KSL | 0–3, the register bits as they are: 0 = 0, 1 = 3, 2 = 1.5, 3 = 6 dB/octave | `40` bits 6–7 |
| +6 | total level | 0–63 (0 = loudest) | `40` bits 0–5 |
| +7 | attack | 0–15 | `60` bits 4–7 |
| +8 | decay | 0–15 | `60` bits 0–3 |
| +9 | sustain level | 0–15 | `80` bits 4–7 |
| +A | release | 0–15 | `80` bits 0–3 |
| +B | waveform | 0–7 | `E0` bits 0–2 |
| +C–+F | reserved | 0 | — |

A change applies to the following notes. Those already sounding keep the
earlier instrument, as in libADLMIDI.

What was asked for and WOPL does not have:

- **Panning:** it is not part of the instrument. The OPL3 only has left,
  right or both per channel (`C0` bits 4–5, at register level). At MIDI
  level it is CC 10 per channel, which libADLMIDI spreads with *soft
  panning*.
- **Fine tuning:** WOPL only has the offset in semitones and the second
  voice's detune. It goes in the WOPLX extension (section 7, positions
  `11`–`12`).
- **Velocity sensitivity:** WOPL only has the per-instrument offset and the
  bank's volume model (6.4). The per-instrument curve goes in WOPLX
  (position `13`).

libADLMIDI has neither per instrument: the Golem applies them before the
engine (it corrects each note's velocity and adds the tuning to the channel's
*pitch bend*). This is phase 2: the format and the addresses are defined
now, and a Golem that does not apply them yet keeps them and returns them
all the same.

### 6.4 Area `02`: bank directory and header

| Address | Contents |
| --- | --- |
| `00 bb 00` | present (read-only), 0/1 |
| `00 bb 01` | bank MSB (*bank select*) |
| `00 bb 02` | bank LSB |
| `00 bb 10`–`2F` | name, 32 characters |
| `01 00 00` | deep tremolo 0/1 (WOPL header; `BD` bit 7) |
| `01 00 01` | deep vibrato 0/1 (`BD` bit 6) |
| `01 00 02` | volume model 0–9, WOPL's value (0 generic … 9 HMI) |
| `01 00 03` | melodic banks (read-only) |
| `01 00 04` | percussion banks (read-only) |

Banks are created or removed by uploading a WOPL (`BLOB`), not through the
map.

### 6.5 The working bank

Decided on 2026-11-03:

- The bank uploaded or edited is the **working bank**. It survives GM System
  On, the stop sweep and resets: the new player is created with it and not
  with the configured bank.
- Only an explicit order replaces it: `SET_PARAM bank` (`.golem bank N`), a
  `BLOB` or recalling a slot. Whoever wants another bank asks for it. Asking
  for the same bank number also replaces it: that is how one goes back to
  the bank as it was.
- It is lost on switching off, unless saved in a slot.
- The Golem keeps it in memory as a WOPLX, with the edits applied. So 1.2's
  defence is kept (a new player on stop, with GM System On and on a bank
  change, because `adl_setBank` on a running player leaves settings of the
  previous bank and sometimes a note kept sounding), without losing what was
  uploaded. Loading the bank from memory takes milliseconds.
- `.opl3 play` takes an optional bank, to save an order:
  `.opl3 play song.mid 58` is the same as `.golem bank 58` followed by
  playing. Without a number, the working bank plays. `.GOLEM` is almost full
  (8020 of 8192 bytes): room will have to be made in it.
- What was left sounding on the OPL3 after a stop (reviewed on 2026-11-04)
  were three different things, all fixed in 1.2.0:
  1. **A note held down, at normal volume.** With SPACE pressed, the Next's
     clean-up stopped the first time it waited for the driver and only got to
     channels 0–6. Found with the capture of the diagnostic firmware; fixed in
     golem-next `1201f8d`.
  2. **Long tails of some instruments** (bank 58, program 107, about 10 s).
     libADLMIDI's All Sound Off (CC 120) only silences the notes still held
     (`noteUpdateAll` with `Upd_OffMute`); a voice already released finishes
     its whole release. Reproduced on the PC: programs 98 and 107 of bank 58
     still sound faintly 3 s after All Sound Off, GM System On, `adl_panic` or
     `adl_rt_resetState`; `adl_reset` or a new player silences them. Fix: a
     new player on stop and with GM System On (firmware `0d1fa5b`). By the
     MIDI standard, All Sound Off ought to silence them: it can be reported to
     libADLMIDI's author.
  3. **A faint beep or hum at the pitch of the last note, which did not go
     away by itself** (not even with `.golem reset`; only on a bank change).
     With all envelopes closed, a voice gives −1 instead of 0 in the negative
     half of its sine (that is how the YMF262 is, and Nuked imitates it); with
     the voice panned to one side, that bit reached the DAC. Found with the
     capture of the MIDI received. Fix: a buffer that does not go beyond 1
     bit comes out as zero (`IdleLevel` in the firmware's
     `include/synth/opl3midi.h` and in `golemd`'s `opl3synth.cpp`). Tested on
     hardware with 1.2.0: nothing sounding after stopping at many points.

### 6.6 Engine settings

In area `10`, section `03` (8.3). Those that create a new player (emulator,
chips, 4-operator channels) cut the notes, with 1.3's 5 ms fade.

## 7. Bank format

**The Golem's format: WOPLX** (decided on 2026-11-03), a superset of WOPL
version 3, the format of libADLMIDI and of Wohlstand's OPL3 bank editor.

### 7.1 WOPLX

A WOPLX is a **normal WOPL version 3** (same signature `WOPL3-BANK`, version
3, same banks and instruments) followed by an extension block:

| Field | Size | Contents |
| --- | --- | --- |
| signature | 4 | `GLMX` |
| version | 2 | 1 (big-endian, like WOPL's fields) |
| length | 4 | bytes of records that follow |
| records | variable | type (1), length (2), data |
| CRC-32 | 4 | IEEE, from the signature to the last record |

Record type `01`, an instrument's extras: bank type (0 melodic, 1
percussion), bank number in the file (2), program or note (1) and subfields
(identifier, length, value):

| Subfield | Value |
| ---: | --- |
| `01` | fine tuning of voice 1, signed cents (1 byte) |
| `02` | fine tuning of voice 2, the same |
| `03` | velocity curve: 0 the bank's, 1–127 Golem curves |

Only the instruments that use an extra are written. A reader that does not
know a record type or a subfield skips it. If the CRC does not match, the
Golem ignores the whole block and uses the bank as WOPL.

Compatibility, checked in libADLMIDI v1.6.2.1's `src/wopl/wopl_file.c`: the
reader reads the header, banks and instruments and does not look at what
comes after. That is why the current firmware, `golemd` and any program with
libADLMIDI load a WOPLX as a WOPL. The reader refuses versions above 3: the
block cannot go in the header.

- The file is still called `.wopl`, so that any program opens it. WOPLX is
  the name of the format.
- If the OPL3 Bank Editor saves a WOPLX, it will most likely lose the block
  (still to be checked). The Golem's tool warns when a bank has lost its
  extras.
- The Golem's velocity curves (what each number does) are defined in
  phase 2.

### 7.2 Where each bank lives

- **On the Next's SD card:** the game carries its `.wopl` and uploads it at
  the start with `BLOB`. Size of one melodic bank plus one percussion bank:
  16983 bytes, 19410 packed, about **6.5 s** on the cable with the music
  stopped. If a game only uses a few instruments, it can upload them through
  area `01`: 143 bytes per instrument (about 46 ms).
- **On the Pi's SD card:** `SD:opl3/` (as now) and the slots.
- **Importing** (decided on 2026-11-03): the Golem only understands
  WOPL/WOPLX. Other formats are converted outside, with two tools that do
  the same, so that the Next's ecosystem does not depend on the PC:
  - `golembank.py` on the PC, like `gseq.py` (`tools/host/golembank.py`,
    done on 2026-11-04): `new` creates an empty bank, `add` puts an `.SBI` in
    as a program or as percussion (`--drum`, `--key`) and `list` says what is
    there. It keeps the WOPLX block as it is. Checked: libADLMIDI loads its
    banks and plays the instruments.
  - A dot command of its own on the Next (it does not fit in `.GOLEM`, which
    is at 8020 of 8192 bytes) that puts `.SBI` files into a `.wopl` on the SD
    card without needing the Golem connected.
  - `.SBI` first, a 2-operator instrument with its 11 registers and its
    name. Then its 4-operator variants and other formats.
- **Contents:** the Golem does not distribute banks taken from commercial
  games. The built-in ones are libADLMIDI's. Users bring their own.

## 8. Area `10`: Golem settings

Address `ss 00 pp`: section and parameter. Sections: `00` general, `01`
MT-32, `02` FluidSynth (in 9) and `03` OPL3.

### 8.1 Section `00`: general (includes `SET_PARAM`)

| `pp` | Setting | Values | Write |
| ---: | --- | --- | --- |
| `00` | volume | 0–100 | yes; the same as `SET_PARAM 00` |
| `01` | fx | 0/1 | yes; `SET_PARAM 01` |
| `02` | MT-32 channels | 0 standard, 1 alternate | yes; `SET_PARAM 02` |
| `03` | thru | 0/1 | yes; `SET_PARAM 03` |
| `04` | keys | 0/1 | yes; `SET_PARAM 04` |
| `05` | OPL3 bank | 0–127 | yes; `SET_PARAM 05` |
| `06` | loud | 0/1 | yes; `SET_PARAM 06` |
| `07` | patch of the active engine: DX7 program, drum kit, otherwise MiniSynth patch | 0–127 / 0–31 / 0–47 | yes; `SET_PARAM 07` (firmware golem-1.5.0) |
| `08` | DX7 cartridge | 0–127 | yes; `SET_PARAM 08` (firmware golem-1.5.0) |
| `09`–`0F` | reserved for future `SET_PARAM`s, with the same number | | |
| `10`–`1F` | engine of MIDI channel 1–16 (the mixer) | as `SET_SYNTH`, `0F` active engine | yes; `SET_PARAM 10`–`1F` (firmware golem-1.5.0) |
| `20` | active engine | as `SET_SYNTH` | no: `SET_SYNTH` |
| `21` | MT-32 ROM set | as `SET_ROM` | no: `SET_ROM` |
| `22`–`23` | SoundFont | 14 bits | no: `SET_SOUNDFONT` |
| `24` | `usb_out` | 0–2 | no: `SET_USB_OUT` |
| `25` | USB MIDI devices | 0–127 | no |
| `26` | engines available | `STATUS` bits | no |
| `27` | sound input from the Next on | 0/1 | no |
| `30` | loudness gain | ×10, 10–160 | yes |
| `31` | reversed stereo of the whole output | 0/1 | yes |
| `32`–`33` | gain of the Next's input | ×100, 0–1600 | yes |
| `34` | MT-32 start-up slot | 0 none, 1–127 | yes; `SAVE` keeps it |
| `35` | OPL3 start-up slot | 0 none, 1–127 | yes; `SAVE` keeps it |
| `40` | audio output | 0 headphones, 1 HDMI, 2 I²S | no: configuration, at start-up |

Start-up slots (decided on 2026-11-04): on switching on, the Golem recalls
those slots. The MT-32 one lasts until the first MT-32 reset (`play` and
games send it before every song): it is mainly for playing with a keyboard.
The OPL3 one becomes the initial working bank (6.5). FluidSynth does not need
one: it already loads each SoundFont's profile. Without a start-up slot,
everything works as now.

`SET_PARAM` *n* and writing `00 00 n` are the same setting: the same rule,
the same value saved by `SAVE`. Settings `20`–`27` are read here and changed
only with their usual command, which is the one that does the loading and
confirms.

### 8.2 Section `01`: MT-32 engine

| `pp` | Setting | Values |
| ---: | --- | --- |
| `00`–`01` | gain | ×100, 14 bits |
| `02`–`03` | reverb gain | ×100, 14 bits |
| `04` | *resampler* quality | 0 none … 4 the best |
| `05` | reversed stereo | 0/1 |
| `06` | reverb | 0 as the music says (the default), 1 forced off, 2 forced on |

The forced reverb (`06`, decided on 2026-11-04) uses Munt's override
(`setReverbOverridden` and `setReverbEnabled`): it ignores the music's reverb
SysEx while it is not 0. It does not touch `fx`, which is still for
FluidSynth only, as released in 1.2.

### 8.3 Section `03`: OPL3 engine

| `pp` | Setting | Values |
| ---: | --- | --- |
| `00` | emulator | 0 Nuked, 1 DOSBox |
| `01` | chips | 1–4 |
| `02` | 4-operator channels | 0 automatic, 1–6 per chip |
| `03`–`04` | gain | ×100, 14 bits |
| `05` | *soft panning* | 0/1 |
| `06` | rhythm mode (the chip's percussion) | 0 as the bank says, 1 yes, 2 no |
| `07` | channel allocation | 0 automatic, and libADLMIDI's modes |

## 9. General MIDI / FluidSynth

The minimum, because nearly everything already goes through standard MIDI:

- **Per channel, with standard MIDI** (it already works, nothing new is
  needed): volume (CC 7), panning (CC 10), expression (CC 11), reverb send
  (CC 91) and chorus send (CC 93), pedals (CC 64–67), RPN 0–2 (*bend*,
  tuning) and the SoundFont 2.01 NRPNs to offset generators (filter,
  envelopes), plus GM/GS/XG resets and MTS tuning.
- **SoundFont:** `SET_SOUNDFONT`, as now.
- **Global effects:** area `10`, section `02`. Writing them changes what is
  playing. `SLOT` (FluidSynth engine) or `BLOB` (type `03`) saves them as the
  SoundFont's `.cfg` profile.

| `pp` | Setting | Encoding (14 bits unless stated) | Range |
| ---: | --- | --- | --- |
| `00` | reverb | 0/1 | — |
| `01`–`02` | room size | ×1000 | 0–1000 |
| `03`–`04` | damping | ×1000 | 0–1000 |
| `05`–`06` | width | ×100 | 0–10000 |
| `07`–`08` | level | ×1000 | 0–1000 |
| `09` | chorus | 0/1 | — |
| `0A` | chorus voices | one byte | 0–99 |
| `0B`–`0C` | chorus level | ×1000 | 0–10000 |
| `0D`–`0E` | chorus speed | ×1000 (Hz) | 100–5000 |
| `0F`–`10` | chorus depth | ×10 (ms) | 0–2560 |
| `11` | chorus type | 0 sine, 1 triangle | — |
| `12`–`13` | polyphony | — | 1–16383 |
| `14`–`15` | gain | ×1000 | 0–10000 |

`fx` (8.1, `SET_PARAM 01`) is still the master switch that already exists:
when off, neither reverb nor chorus sounds, whatever `00` and `09` (the
profile's) say.

### 9.1 Status (2026-11-08)

Done in the firmware (the fork's PR #17) and in `golemd`, with the same code
(`golem/fxparams`):

- The whole of section `02`, with the ranges of the table. Values are kept
  in the protocol's units, so what is written reads back the same. A 14-bit
  value can be written in halves; if together they go out of range,
  `ERROR 04` on the byte that completes it, and nothing changes.
- `BLOB` type `03`: the profile in the format of mt32-pi's SoundFont `.cfg`
  files (`key = value`, `#` and `;` for comments, sections ignored), with two
  new keys the Golem also reads in the profiles on the SD card:
  `chorus_type` (`sine`, `triangle`) and `polyphony`. Downloading gives what
  is playing; uploading starts from what is playing, so the keys it does not
  carry stay as they were. An unknown key or a value out of range gives
  `ERROR 04` and nothing is applied.
- What is written lasts until the SoundFont changes, which goes back to its
  profile. `SAVE` does not keep it; for that there is `SLOT`, or copying the
  downloaded `.cfg` to the Pi's SD card next to the SoundFont.
- **Change:** with `fx` on, reverb and chorus now follow `00` and `09`
  (before, `fx on` turned both on).
- Tested on the PC (`tests/test_fxparams.cpp`) and in `golemd` with real
  FluidSynth (`tests/test_params.py` with a SoundFont).
- On the Next: `.gparam get 10 8000 16`, `.gparam set 10 8000 …`,
  `.gparam save fx FILE` and `.gparam put fx FILE`.

## 10. The API on the Next

### 10.1 In a library, not in `GOLEM.DRV`

The driver's resident part takes 510 of 512 bytes, and the architecture has
already decided that it does not interpret the protocol
([golem-architecture.md](golem-architecture.md)). The API is a client library
(MIT, like GSEQ and the MIDI input one) on top of `WRITE` and `READ`, as `.s`
for assembler and `.bas` for ZX Basic. The driver does not change. Nor does
it fit in `.GOLEM`. Decided on 2026-11-04.

### 10.2 Calls

| Routine | What it does |
| --- | --- |
| `gp_init` | work areas and sizes (10.3) |
| `gp_info` | asks `GET_INFO`; leaves page 0 in a block |
| `gp_write` | area, address, data, length, confirm or not |
| `gp_read` | area, address, destination, length |
| `gp_blob_put` / `gp_blob_get` | uploads or downloads a file from 8 KiB banks |
| `gp_slot` | save, recall, name or delete |
| `gp_opl_open` / `gp_opl_close` | register session |
| `gp_opl_write` | register and value into the copy; sent by the pump |
| `gp_update` | the pump: once per frame, with a `WRITE` budget as `GsPump`; builds frames, reads replies, counts time-outs |
| `gp_result` | state of the last operation: in progress, done, error and code |

Nothing waits inside: each operation is started and finished in `gp_update`.
There is one operation with a reply in progress at a time, plus the
`OPL3_REG` stream, which expects no reply.

### 10.3 Memory

| Buffer | Size | For |
| --- | --- | --- |
| output | 16 bytes, between `$4000` and `$FFFF` | `WRITE` |
| output frame | 64 bytes (more for long messages) | the frame being sent |
| receive | 16 bytes | `READ` |
| reply frame | 20 + the longest read (276 for 256) | `DATA` and `INFO` |
| copy of the OPL3 registers | 512 bytes per chip | only with a register session |

A game with little memory reads in small chunks (32 bytes, for example, with
a 52-byte reply frame).

### 10.4 Timing

- At 31250 baud about 63 bytes arrive per frame at 50 Hz. With 16-byte reads
  it takes four `READ`s per frame not to lose a long reply.
- Time-out: 10 frames for the fast commands, 1500 for the slow ones
  (`BLOB END`, `SLOT`), as `.golem` with SoundFonts.
- Each 16-byte `WRITE` blocks the frame interrupt for up to about 0.7 ms at
  3.5 MHz ([driver-api.md](driver-api.md)): the same rules as GSEQ.

### 10.5 With GSEQ on the same cable

Decided on 2026-11-04:

- With GSEQ, a single pump drives the UART: GSEQ's. The library does not
  call `WRITE`: it hands its messages to GSEQ's queue.
- GSEQ shares out each frame's budget: first the music, then the rest with
  what is left, never cutting a message.
- GSEQ's queue has to take long messages (today `gs_send` takes up to 16
  bytes, and one frame's `OPL3_REG` message is up to 62).
- Without GSEQ (an editor, a game without MIDI music), the library uses its
  own pump, `gp_update`.
- Reading (`READ`) is done by whoever has the pump, who passes the Golem
  replies to the library, just as the MIDI input library sets them apart.

### 10.6 Status (2026-11-06)

- `src/lib/gparam.s` (MIT): `gp_init`, `gp_set_sender`, `gp_info`,
  `gp_write`, `gp_read`, `gp_blob_put`, `gp_blob_get`, `gp_update`, `gp_feed`
  and `gp_result`. `GP_MAX_DATA` (1-256) is defined before including it:
  three buffers of `GP_MAX_DATA` plus a seventh plus 24 bytes. Tested in the
  simulator against a model of the protocol (`tools/ci/gparam_model.py`) and
  against a real golemd (`tools/ci/test_gparam.py --golemd`), which has the
  same code as the firmware.
- Files (`BLOB`) live in 8 KB banks, with 24-bit sizes and positions:
  DMXOPL3, bank 72, which plays at start-up, takes 116 KB as WOPL (11 melodic
  banks and 3 percussion ones); banks 0-71 are about 17 KB.
- `.GPARAM` (`src/dot/gparam.s`), to test on the hardware and load OPL3
  banks from the Next's card: `info`, `get`, `set`, `put` (uploads a WOPL of
  up to 512 KB: it becomes the working bank), `save` (downloads the working
  bank, up to 128 KB) and `sbi` (a 2-operator `.SBI` instrument as a program
  of melodic bank 0 or a note of percussion bank 0: the native tool of
  decision 5; it gives the same record as `golembank.py add`, checked with
  the firmware's decoder).
- `gs_send_long` in GSEQ (10.5): a message of any length, whole, once the
  music that was due has gone; once started it goes before everything else.
  `gp_set_sender` takes it as it is. Tested with the library sending through
  GSEQ while a song plays: the music comes out byte for byte the same.
- ZX Basic: the library as a loadable 8 KB bank (`src/lib/gparam_bank.s`,
  `GPAR4000.BIN`...`GPARE000.BIN` with `tools/build-gparam-bank.ps1`,
  signature "GPAR" at +27) and `src/lib/gparam.bas` (`GpInit`, `GpInfo`,
  `GpRequest`, `GpWrite`, `GpRead`, `GpFileBlock`, `GpBlobPut`, `GpBlobGet`,
  `GpUpdate`, `GpResult`). It writes and reads with `GOLEM.DRV` by itself: it
  is not for use while GSEQ plays. Tested compiled with ZX Basic 1.18.7 in
  the simulator (`tools/ci/test_gparam_bas.py`).
- Still to do: `gp_slot` and the OPL3 register session (`gp_opl_*`, waiting
  for the DRO capture).

## 11. Transports

The messages are always the same. Only the reply port changes (3.7). State
today:

| Transport | Firmware | `golemd` |
| --- | --- | --- |
| The Next's UART (`GOLEM.DRV`) | requests and replies | the same |
| USB MIDI (an interface on the Pi) | MIDI yes; Golem requests ignored | the same |
| Network: RTP-MIDI and UDP | MIDI yes; requests are answered through the UART (1.4) | none |

`golemd` will get networking by porting the firmware's RTP-MIDI and UDP code
(`src/net/applemidi.cpp`, `src/net/udpmidi.cpp`, GPL-3), with Linux sockets
instead of Circle's (decided on 2026-11-04). One service and one
configuration, with no separate programs. Like the firmware's, it serves one
computer at a time and only receives: sending MIDI by RTP, which is needed to
answer an editor over the network (3.7), is added to both.

An editor in the browser talks to a system MIDI port. It reaches the Golem by
RTP-MIDI over the network, through a USB MIDI interface on the PC connected
to one on the Pi or, later, with the Pi as a USB device (Linux only).

What another port sends mixes with what the Next sends, and the last write
wins. `NOTIFY` (a port subscribes and gets `CHANGED` when another changes
something, so that the editor follows the game) is left for a later version
(decided on 2026-11-04). Until then, the editor reads the values again when
it needs to. Command `0E` and reply `46` stay reserved. Nothing will ever be
sent by the UART without a subscription.

## 12. Versions and compatibility

- Frame and version `01` untouched. Protocol revision 1.1 in `GET_INFO`.
- Detection: bit 7 of the `STATUS` capabilities and then `GET_INFO`. Without
  that bit, the firmware is 1.3 or older and has none of this.
- 1.2 clients do not change: they send no new commands, `STATUS` keeps its
  17 bytes, and they get no new frames because they do not ask for them.
- mt32-pi's original SysEx messages and Roland, GM, GS and XG ones stay the
  same. RQ1 goes from no answer to an answer.

Clashes with what exists, to decide:

2. **Requests and replies by USB and network.** By USB they are ignored. By
   network they are served, but the reply goes to the Next by the UART, mixed
   with what the Next expects. Changing it (3.7) does not affect what the
   Next sends, and removes that crossing.
3. **`GolemMaxPayload` = 8** in the firmware. It has to be raised for `DATA`
   and `INFO`, checking that the serial transmit buffer takes a frame of
   about 270 bytes.
4. **GM System On and the working bank** (6.5). Decided: the new player is
   created with the working bank.
5. **`ACCEPTED` on the fast commands** (3.5). Decided: they do not send it.

## Sources

- Code: Munt 2.7.0 (`mt32emu/src/Synth.cpp`, `MemoryRegion.h`,
  `Structures.h`), libADLMIDI v1.6.2.1 (`include/adlmidi.h`,
  `src/wopl/wopl_file.c`, `src/adlmidi_cvt.hpp`), FluidSynth 2.3.1
  (`src/synth/fluid_synth.c`), the mt32-pi fork (`src/mt32pi.cpp`,
  `src/synth/opl3synth.cpp`) and `golemd`.
- Roland MT-32 manual, MIDI implementation (DT1 of up to 256 bytes, 20 ms
  intervals, “only the valid data”).
- [MIDI Association: SysEx ID policies, 15 October 2025](https://midi.org/new-midi-association-sysex-id-policies-as-of-oct-15-2025).
