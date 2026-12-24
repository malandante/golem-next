# golem-next programmer's guide

How to put MIDI music and sound into your own Next program: from a BASIC
program, from ZX Basic (Boriel / NextBuild) or from assembler. The user guide
([`user/guide.md`](user/guide.md)) covers installing the driver and the Pi; this
guide assumes `GOLEM.DRV` is installed.

There are three levels; pick the one that fits:

| Level | What you use | Good for |
| --- | --- | --- |
| 1. Dot commands | `.golem play`, `.golem note`, `.golem engine` … from BASIC | Menus, jukeboxes, loaders, intros. The command takes over until the song ends. |
| 2. GSEQ library | `GSEQ*.BIN` bank + `gseq.bas` (ZX Basic), or `gseq.s` (assembler) | Games: music that plays while the game runs, with loops, pause, song changes and sound effects. |
| 3. The driver directly | `M_DRVAPI` calls to `GOLEM.DRV` | Your own MIDI: real-time notes, your own sequencer, SysEx. |
| 4. MIDI input | `midiin.bas` (ZX Basic) or `midiin.s` (assembler) | Reading a keyboard: on the Golem's USB, or a DIN keyboard on a joystick port. |
| Without the driver | NextRegs and UART ports (section 4) | Programs that already drive a UART themselves. |

All of them are MIT licensed: you can ship them inside closed or commercial
programs if you keep the copyright notice (`LICENSE`).

## Quick start: Golem music in your game

The shortest path, for a game that already has AY music:

1. **Detect.** Ask once, at start-up, what the user has, and keep the AY
   music for the cases without a Golem. In ZX Basic:

   ```basic
   #include "golemdet.bas"
   dim golem as ubyte
   golem=GolemDetect(0)    ' GD_GOLEM or GD_EXTERNAL: MIDI; otherwise AY
   ```

   C and assembler have the same call, and a NextBASIC loader can ask with
   `.golem engine`: section 1.1. The user installs `GOLEM.DRV` once, in the
   autoexec (user guide, section 4); `.install` of a driver that is already
   installed fails, so a loader should not install it again.
2. **Convert the music** with `gseq.py` (section 2.1): one `.GSQ` per song,
   with `--loop` for in-game music.
3. **Play it** with the GSEQ library (section 2.2 for ZX Basic, 2.4 for
   assembler): `GsInit`, `GsOpen`, `GsStart`, and one `GsPump` per frame. Keep
   the AY music for the other results.
4. **Release** the driver when the game ends (`GsStop`, then RELEASE).

The music then plays on whatever the user has: a Golem (MT-32 or General
MIDI), or a real MIDI synth on a joystick port with `.golem output left|right`.
Your game does not need to know which.

## 1. Dot commands from BASIC

```basic
10 .install "c:/nextzxos/GOLEM.DRV"
20 .golem rom new
30 .mt32 play "c:/music/intro.mid"
40 .gm play "c:/music/level1.mid"
```

- `.mt32`, `.gm` and `.opl3` switch the Golem to MT-32, General MIDI
  (FluidSynth) or General MIDI on OPL3 FM first;
  `.golem` leaves the engine as it is. With an external MIDI synth instead of a
  Golem they play anyway.
- Every error is a normal NextZXOS error report, so `ON ERROR` works.
- `play` returns when the song ends or when the user presses SPACE.
- Engine, ROM set and SoundFont changes are not saved on the Pi: set them at
  the start of your program if you need them.
- Each `play` prints three lines. A jukebox that plays many songs in a row
  without clearing the screen will stop at `Scroll?`; `CLS` between songs
  avoids it.

### 1.1 Detecting the Golem

Before choosing its music, a program asks what the user has. The detection
library (`golemdet`, in `lib/`) asks GOLEM.DRV and the Golem, and gives one
of five answers:

| Result | Value | What the user has | Music |
| --- | ---: | --- | --- |
| `GD_NONE` | 0 | No GOLEM.DRV | AY |
| `GD_SILENT` | 1 | GOLEM.DRV, but nothing answered: the Pi is off, not connected or still booting | AY |
| `GD_GOLEM` | 2 | A Golem answered; its state is in the status bytes | MIDI |
| `GD_EXTERNAL` | 3 | GOLEM.DRV set to a joystick port (`.golem output left\|right`): an external MIDI synth, which cannot answer | MIDI |
| `GD_BUSY` | 4 | Another program holds GOLEM.DRV | AY |

With `GD_GOLEM`, the seven status bytes say which engines the Golem has
(`GD_ST_ENGINES`: bit 0 MT-32, bit 1 FluidSynth, bit 2 OPL3, bit 3 MiniSynth,
bit 4 DX7, bit 5 drums), which one is active (`GD_ST_ENGINE`: 0 MT-32,
1 FluidSynth, 2 OPL3, 3 MiniSynth, 4 DX7, 5 drums), the MT-32 ROM set
(`GD_ST_ROM`) and the SoundFont (`GD_ST_SOUNDFONT`, two 7-bit bytes). They
are all 127 when the Golem did not tell.

Call it once, at start-up, before acquiring GOLEM.DRV: it acquires and
releases the driver itself. It needs interrupts on (it waits with `HALT`)
and the ROM at `$0000-$3FFF`, which is the normal state of ZX Basic and C
programs; the code must be above `$4000`. With no Golem it takes the time
given: 0 means the default, half a second. A program started from the
autoexec at power-on may run before the Pi has booted (about 5 seconds):
give it 250 frames there.

**ZX Basic** (`golemdet.bas`, with `golemdet.s`, `mt32_api.inc` and
`golem_api.inc` next to it; full example in `examples/golemchk.bas`):

```basic
#include "golemdet.bas"
dim golem as ubyte
golem=GolemDetect(0)
if golem=GD_GOLEM then
    if gdStatus(GD_ST_ENGINE)=0 then print "MT-32" else print "General MIDI"
elseif golem=GD_EXTERNAL then
    print "External MIDI synth"
else
    print "AY music"
end if
```

**C** (z88dk; `lib/z88dk/golemdet.h` and `golemdet.asm`; tested with
sccz80):

```c
#include "golemdet.h"
unsigned char golem = golem_detect(0);
if (golem == GD_GOLEM || golem == GD_EXTERNAL) {
    /* MIDI music; golem_status[GD_ST_ENGINE] says which engine */
} else {
    /* AY music */
}
```

Build it with `golemdet.asm` and the folder of the library for the
assembler: `zcc +zxn ... main.c lib/z88dk/golemdet.asm -Ilib/z88dk -Ca-Ilib`.

**Assembler** (sjasmplus; `golemdet.s` after `mt32_api.inc` and
`golem_api.inc`):

```asm
        ld b,0                  ; frames to wait: 0, half a second
        call gd_detect          ; A = GD_*; gd_status holds the Golem's state
        cp GD_GOLEM
        jr z,midi_music
```

`gd_detect` keeps `IX` and `IY`. `golemdet.s` uses only syntax that both
sjasmplus and z88dk's z80asm accept.

**NextBASIC** has no library. `.golem engine` waits until the Golem
confirms and fails with an error report otherwise (no driver, no answer), so
a loader can ask with it (a sketch: check it on your machine):

```basic
10 ON ERROR GO TO 100
20 .golem engine mt32
30 ON ERROR
40 LET golem=1: GO TO 200
100 ON ERROR
110 LET golem=0: REM no driver or no Golem: AY music
200 REM ... load and start the game, telling it golem
```

Use `fluidsynth` instead of `mt32` for General MIDI music. An external synth
on a joystick port gives no answer, hence the error: to support it too, use
the libraries.

## 2. GSEQ: music in a game

### 2.1 Convert the music

GSEQ is MIDI already merged, timed in milliseconds and checked on the PC, so
the Next only compares times and copies bytes. Convert with
`gseq.py` (Python 3; `tools/gseq.py` in the SD package, `tools/host/gseq.py`
in the repository):

```
python tools/gseq.py title.mid -o TITLE.GSQ
python tools/gseq.py level1.mid -o LEVEL1.GSQ --loop --report level1.json
python tools/gseq.py boss.mid -o BOSS.GSQ --loop-start-ms 4000 --target mt32
```

- `--loop` repeats the whole song; `--loop-start-ms N` jumps back to
  millisecond N; `loopStart` / `loopEnd` markers in the MIDI file also work.
- `--target mt32|gm` records which synth the music was written for
  (`gsInfo(9)` reads it back).
- `--sysex-gap MS` adds silence after each SysEx, needed by a real MT-32,
  not by the Golem.
- Read the report: it warns about passages that need more than the cable
  carries (3125 bytes/s) and notes left sounding at the loop point.

A `.GSQ` file is loaded into 8K banks. One file may take several banks, and
several short files can share banks (each starts at an offset you choose).

### 2.2 ZX Basic step by step

You need from the package: one library bank (`lib/GSEQ4000.BIN` …
`lib/GSEQE000.BIN`) and `lib/gseq.bas`. The library is a whole 8K bank, mapped
into one MMU slot only during each call, so it costs no fixed memory.

**Choose two MMU slots:**
- the **library slot**: where the library bank is mapped during calls,
  slot 2 to 7 (NextReg `$52`–`$57`). Load the `.BIN` built for that slot:
  `GSEQ4000.BIN` for slot 2 (`$4000`), `GSEQC000.BIN` for slot 6 (`$C000`)
  and so on;
- the **data window**: where the music banks are mapped while the library
  reads them (NextReg `$50`–`$57`, not the library slot). Slot 0 or 1 are
  fine.

During each call those two slots change and are then put back, so nothing your
program needs at that moment may be in them: not the stack, not your interrupt
routine, not `gsBankTable` and not a message given to `GsSend`.

```basic
#define GS_MAX_BANKS 8                 ' optional: smaller bank table
#include "gseq.bas"

' 1. Load the library and the music into banks of your choice
LoadSDBank("GSEQ4000.BIN",0,0,0,60)    ' library: bank 60, built for slot 2
LoadSDBank("LEVEL1.GSQ",0,0,0,61)      ' music: banks 61, 62, ... as needed

' 2. Tell the binding where the library is, and set it up
GsSetLibrary(60,$52)                   ' bank 60, mapped in slot 2 ($52)
if GsInit($51,1,0)=GS_FAILED then ...  ' window in slot 1, key table on, all channels

' 3. Take the driver for the whole game
'    (DriverCall: see section 3.2; function 1 = ACQUIRE)

' 4. Open and start a song
gsBankTable(0)=2: gsBankTable(1)=61: gsBankTable(2)=62   ' count, then banks
if GsOpen(0)=GS_FAILED then ...        ' 0: the file starts at the bank start
if GsStart(NowMs())=GS_FAILED then ...

' 5. In the game loop, once per frame (or more often)
st=GsPump(NowMs(),4)
```

**The clock.** Every call that takes `now` wants a free-running millisecond
counter; only differences modulo 65536 matter. From the ROM frame counter:

```basic
function NowMs() as uinteger
    ' FRAMES (23672) counts video frames: 20 ms each at 50 Hz.
    return (peek(23672)+256*peek(23673))*20
end function
```

The product wraps at 65536 together with the counter, which is all the library
needs. At 60 Hz a frame is 50/3 ms: multiply the 24-bit `FRAMES` (23672–23674)
by 50 and divide by 3 in 32 bits. Interrupts must be on for `FRAMES` to count.
A clock of your own works the same.

`× 20` is close, not exact: the Next's frame length depends on the machine
timing and on the video timing (`REG 17`, bits 2–0), because VGA 1–6 run the
whole machine from a faster clock. At 50 Hz, in ms:

| `REG 17` & 7 | Video | 48K timing (312 lines) | 128K/+3 timing (311 lines) |
| --- | --- | ---: | ---: |
| 0 | HDMI, VGA 0 (28 MHz) | 19.968 | 20.259 |
| 1 | VGA 1 (28.57 MHz) | 19.569 | 19.854 |
| 2 | VGA 2 (29.46 MHz) | 18.976 | 19.253 |
| 3 | VGA 3 (30 MHz) | 18.637 | 18.909 |
| 4 | VGA 4 (31 MHz) | 18.036 | 18.299 |
| 5 | VGA 5 (32 MHz) | 17.472 | 17.727 |
| 6 | VGA 6 (33 MHz) | 16.943 | 17.190 |

With `× 20` a song runs 1.3 % slow in HDMI with +3 timing and 18 % fast in
VGA 6. For exact time, read `REG 17` once at start-up and use the frame length
from the table (in 1/256 ms steps, for example). `.gsq` and `.golem play` do
this already by counting raster lines.

**The budget.** The second parameter of `GsPump` is how many 16-byte writes the
call may make. Once per frame, 1 gives 800 bytes/s and 4 covers the whole cable.
A quiet song costs one write whatever the budget, so 4 is a good default; use
1 if a frame has no time to spare and call more often. Measured worst case with
budget 4 and the driver: about 67,000 T-states, 12 % of a 50 Hz frame at
28 MHz, and only during bursts such as long SysEx dumps.

**Pause, resume, stop:**

```basic
st=GsPause(NowMs())     ' silences the synth: volume 0, notes and sound off
st=GsResume(NowMs())    ' restores each channel's volume and re-strikes held notes
st=GsStop()             ' sustain off, notes off, volume back to 100
```

The cleanup messages go out over the next `GsPump` calls, so keep pumping. A
real MT-32 ignores "All Sound Off" (CC120), which is why pause also sets the
volume to 0.

**Changing song.** Stop, pump until nothing is pending, open the next one:

```basic
st=GsStop()
do
    st=GsPump(NowMs(),4)
    st=GsQuery()
loop while gsBusy<>0
gsBankTable(0)=1: gsBankTable(1)=70
st=GsOpen(0): st=GsStart(NowMs())
```

`GsStart` also cleans the synth before the song (notes and sustain off, volume
100), and the song clock waits until that has left.

**Sound effects.** Send any MIDI message of up to 16 bytes; it goes out in the
next pump, before the music, never in the middle of a music SysEx:

```basic
dim fx(0 to 2) as ubyte
fx(0)=$99: fx(1)=42: fx(2)=100           ' channel 10, closed hi-hat
st=GsSend(@fx(0),3)
```

If your effects use their own channels, keep those channels out of the
library's cleanups, or a pause would silence them too. The third parameter of
`GsInit` is the channels the cleanups may touch, bit n = MIDI channel n+1,
0 = all:

```basic
GsInit($51,1,$FDFF)     ' every channel but 10
```

`GsSend` returns `GS_FAILED` with `gsError=GS_ERR_STATE` while the previous
effect has not left yet; try again after the next pump.

**State and errors.** Every function returns the state (`GS_STOPPED`,
`GS_PLAYING`, `GS_PAUSED`, `GS_ENDED`, `GS_ERROR`) or `GS_FAILED` (255) with
the reason in `gsError`:

| `gsError` | Meaning |
| --- | --- |
| 1 `GS_ERR_FORMAT` | Not a GSEQ file, or the offset is past the first bank |
| 2 `GS_ERR_VERSION` | GSEQ major version not 1 |
| 3 `GS_ERR_CHECKSUM` | File damaged or incompletely loaded |
| 4 `GS_ERR_RECORD` | Malformed record found while playing |
| 5 `GS_ERR_DRIVER` | `GOLEM.DRV` returned an error (not installed, not acquired) |
| 6 `GS_ERR_STATE` | Call not valid now (pause while stopped, effect still waiting…) |
| 7 `GS_ERR_LIBRARY` | Library bank not loaded or wrong slot (checked by the binding) |

`GsQuery()` also fills `gsInfo`: state, error, last notice, loops played
(2 bytes), song time in ms (4 bytes) and target synth (0 any, 1 MT-32,
2 General MIDI); `gsBusy` is 1 while bytes or a cleanup are still pending.

**Finish.** Stop, pump until `gsBusy=0`, then release the driver
(function 5).

### 2.3 Interactive music (GSEQ 1.1)

The music can change with the game at points the composer chose, like
LucasArts' iMUSE: jump to another section when a phrase ends, bring layers
in and out, fade between variations, get a signal at a beat. The full design
is in [`m6-interactive.md`](m6-interactive.md) (in Spanish).

**In the MIDI file** (any sequencer that saves SMF), as marker or text events:

| Event | Meaning |
| --- | --- |
| `label:fight` | A place jumps can go to |
| `jump:1:fight` | If hook 1 is armed when the music passes here, jump to `fight`. Hook 0 always jumps (that is how a section loops) |
| `mark:5` | Tell the game the music passed here |
| `layer:2:10:on` / `off` | With hook 2 armed, bring channel 10 in (or silence it) here |
| `volume:3:6:0:2000` | With hook 3 armed, fade channel 6 to 0 over 2000 ms from here |

Hooks 1–127 are used once; 128–255 stay armed until changed. Notes sounding
when a jump is taken end at their own time; the converter works that out on
the PC. `gseq.py` prints the labels with their index, for `GsGoto`.

**In the game:**

```basic
st=GsArm(GS_HOOK_JUMP,1)        ' the fight starts: jump when the phrase ends
st=GsArm(GS_HOOK_LAYER,2)       ' drums come in at the next prepared point
st=GsFade(%0000000000111100,0,2000,1)   ' channels 3-6 fade out in 2 s, then silent
st=GsFade(%0000001111000000,127,2000,0) ' channels 7-10 fade in
st=GsLayer(10,1)                ' channel 10 back now (and GsFade it up if it was faded)
st=GsJumpAtMark(5,1)            ' arm hook 1 when the music passes mark 5
st=GsGoto(1,NowMs())            ' go to label 1 now: notes are cut
st=GsQuery()                    ' gsInfo(10) last mark, (11) marks seen, (12) armed jump
```

A file with these events still plays on an older library, straight through.

**Try it:** `midi/INTERACT.GSQ` in the package (made from `INTERACT.MID` by
`tools/host/make_interactive_demo.py`) is a General MIDI demonstration:
`.golem engine fluidsynth`, then `.gsq INTERACT.GSQ`. A calm section loops
with a tension variation at volume 0 and the drums silenced. Keys: **1** arms
the jump to the fight (through a bridge, at the end of the calm phrase),
**2** the way back, **3** brings the drums in at the next two-bar point,
**T** crossfades calm and tension in 2 s, **D** drums in or out at once.

### 2.4 Assembler

Include `lib/gseq.s` (with `lib/mt32_api.inc`) in your program and call the
routines directly. Same rules: carry set on error with `A` = error code,
otherwise `A` = state; `IX` is kept, `IY` is never used, `AF`, `BC`, `DE`,
`HL` are not kept; the ROM must be in MMU0/1 during calls (the driver needs
it).

| Routine | Input |
| --- | --- |
| `gs_init` | `HL` = 16-byte output buffer (between `$4000` and `$FFFF`), `A` = NextReg of the data window, `DE` = 2048-byte key table or 0 |
| `gs_set_channels` | `HL` = channels the cleanups may touch (bit n = channel n+1) |
| `gs_open` | `HL` = bank table (count, then banks), `DE` = offset in the first bank |
| `gs_start` | `DE` = now (ms) |
| `gs_pump` | `DE` = now, `B` = write budget; returns the state |
| `gs_pause` / `gs_resume` | `DE` = now |
| `gs_stop` | — |
| `gs_send` | `HL` = message, `B` = length (1–16) |
| `gs_send_long` | `HL` = message of any length, `DE` = length (0 only asks); carry while the previous one is still going |
| `gs_query` | returns `A` = state, `HL` = 10-byte information block; Z clear while busy |

```asm
        ld hl,out_buffer        ; 16 bytes, above $4000
        ld a,$51                ; read the music through slot 1
        ld de,key_table         ; 2048 bytes, or 0
        call gs_init
        ; acquire the driver (section 3), then:
        ld hl,bank_table        ; db 2, 61, 62
        ld de,0
        call gs_open
        jr c,error
        call read_clock_ms      ; your clock, into DE
        call gs_start
frame:  ; once per frame
        call read_clock_ms
        ld b,4
        call gs_pump
        jr c,error
```

Short of fixed memory? Use the bank instead (`GSEQ*.BIN`): map it in its slot
and `CALL` slot address + 3 × n, with n = 0 init (`A` = window NextReg, `B` =
key table on/off, `HL` = channel mask), 1 open (`HL` = bank table, `DE` =
offset), 2 start, 3 pump, 4 pause, 5 resume, 6 stop, 7 send, 8 query. The bank
holds its own buffer, bank table copy and key table, and maps the ROM in
MMU0/1 for each call itself. `"GSEQ",1,0` at slot address + 27 lets a loader
check it.

## 3. The driver directly

### 3.1 Calls

All calls go through `RST $08` / `M_DRVAPI` (`$92`) with `C` = driver ID
(`MT32_DRIVER_ID`, `$2D` until NextZXOS assigns an official one; always use the
constant) and `B` = function. Carry clear means success; carry set means error
with `A` = code (`A` = 0: function not supported or no driver).

| `B` | Function | Input | Output |
| --- | --- | --- | --- |
| 0 | QUERY | — | `BC` = `"MT"`, `DE` = ABI version (`$0003`), `L` = capabilities (bit 0 partial write, bit 1 non-blocking read, bit 2 output select), `H` = output (0 Golem, else a joystick port) |
| 1 | ACQUIRE | — | Exclusive use: sets the Pi UART to 31250 8N1 and routes it to the chosen output; with the Golem, also turns on I²S audio from the Pi |
| 2 | WRITE | buffer, `DE` = length | `BC` = bytes taken (at most 16), `HL`/`DE` = what is left |
| 3 | STATUS | — | `C`: bit 0 acquired, bit 1 TX full, bit 2 TX empty, bit 3 RX has data; `B`: the raw UART status byte (bit 7 line in break, 6 framing error, 5 byte after an error, 2 RX overflow) |
| 4 | DRAIN_STATUS | — | `BC` = `$FFFF` when everything has left |
| 5 | RELEASE | — | Gives the UART and I²S settings back as they were |
| 6 | READ | buffer, `DE` = room | `BC` = bytes received (at most 16) |
| 7 | SET_OUTPUT | `E` = 0 Golem (Accelerator header), 1 left joystick port, 2 right | — (from the next ACQUIRE on) |

A game does not need `SET_OUTPUT`: the user chooses the output once with
`.golem output`, and every program that acquires the driver follows it. Read
`H` from `QUERY` if the game wants to know (for example, to avoid that joystick
port while music plays).

Errors: 1 busy (another program has it), 2 not acquired, 3 invalid parameter.

**The buffer pointer:** a dot command passes it in `HL`; a normal program or
NEX passes it in `IX` (NextZXOS hands it to the driver in `HL`). Save `IX` if
your compiler uses it.

**Rules:**
- **ROM in MMU0/1** during the call (NextRegs `$50` and `$51` = `$FF`).
- **Buffers between `$4000` and `$FFFF`**, visible during the call.
- **Never wait inside:** `WRITE` takes what fits (up to 16 bytes) and returns.
  Keep the rest and send it on the next call. Check `BC`, not just the carry.
- **Not from an interrupt routine.** NextZXOS runs driver calls with
  interrupts off, so a call that covers the frame interrupt loses it. Make your
  calls right after the interrupt, or count time with something else.
- **Release** before your program ends, so others can use the driver.

### 3.2 Examples

Assembler, a note on channel 1:

```asm
        include "mt32_api.inc"

        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_QUERY
        rst $08
        db NEXTZXOS_M_DRVAPI
        jr c,no_driver
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_ACQUIRE
        rst $08
        db NEXTZXOS_M_DRVAPI
        jr c,busy

        ld ix,note_on           ; a NEX program: pointer in IX
        ld de,3                 ; length
send:   ld c,MT32_DRIVER_ID
        ld b,MT32_FN_WRITE
        rst $08
        db NEXTZXOS_M_DRVAPI
        jr c,failed
        ld a,d                  ; DE = bytes still to send
        or e
        jr z,sent
        add ix,bc               ; skip the BC bytes taken, send the rest
        jr send                 ; (a game would return and retry next frame)
sent:
        ; ... later, note off and RELEASE (function 5)

note_on: db $90,60,100          ; must be above $4000
```

ZX Basic, a function to call the driver without a buffer (QUERY, ACQUIRE,
STATUS, RELEASE):

```basic
function fastcall DriverCall(fn as ubyte) as ubyte
    ' returns 1 on success, 0 on error
    asm
        push ix
        ld b,a
        ld c,$2d                ; MT32_DRIVER_ID
        ld hl,0
        ld de,0
        rst $08
        db $92                  ; M_DRVAPI
        pop ix
        ld a,0
        jr c,driver_failed
        inc a
    driver_failed:
    end asm
end function

if DriverCall(0)=0 then print "GOLEM.DRV not installed": stop
if DriverCall(1)=0 then print "GOLEM.DRV in use": stop
' ... GSEQ or your own writes ...
DriverCall(5)
```

### 3.3 Talking to the Golem

The Golem answers a small SysEx protocol over the same cable: switch engine
(MT-32 / FluidSynth), ROM set and SoundFont, and report its state. Requests
and replies are in [`mt32-pi-control.md`](mt32-pi-control.md) (in Spanish;
`docs/golem-protocol.md` in the SD package). Each order is acknowledged with
`ACCEPTED` and then `READY` or `ERROR`, matched by a transaction number; read
the replies with `READ`. A SoundFont change can take seconds, and the Pi does
not listen to MIDI meanwhile: wait for `READY` before playing. The source of
`.golem` (`src/dot/golem/golem_client.s`) is a complete client.

**Active Sensing.** If the Next is reset in the middle of a song (F4, or the
reset button), no Note Off ever arrives and the Golem would keep the notes
sounding. While your music plays, send the byte `FE` (MIDI Active Sensing)
whenever 250 ms have passed without sending anything. The Golem (firmware
golem-1.4.0) then cuts the sound 330 ms after the `FE` stop, if keys or a
sustain pedal are still down; a song that ended normally keeps its natural
fade. Stop sending `FE` when the music stops. The GSEQ library and
`.golem play` already do it; only a player of your own needs to. A real
MT-32 or other synth on the joystick port reacts to `FE` the same way.

### 3.4 Sound parameters: instruments and banks

From firmware golem-1.3.0 and golemd, the
Golem's OPL3 instruments and banks can be read and changed from the Next while
it plays: one instrument byte, a whole instrument (128 bytes), or the whole
bank as a WOPL file. The protocol is in `docs/sound-params.md` (in Spanish).
The client library `src/lib/gparam.s` (MIT, assembler) does the framing, the
checksums, the 7-in-8 packing and the waiting: start an operation (`gp_info`,
`gp_write`, `gp_read`, `gp_blob_put`, `gp_blob_get`), then call `gp_update`
once per frame until it is done. With GSEQ playing, its pump has to be the
only one sending: call `gp_set_sender` with `HL = gs_send_long` and the
library queues its messages in GSEQ, which sends each one whole once the
music due has gone.

ZX Basic programs use the library as a loadable 8K bank (`GPAR4000.BIN` ...
`GPARE000.BIN`, built by `tools/build-gparam-bank.ps1`) through
`src/lib/gparam.bas`: `GpSetLibrary(bank, slot)`, `GpInit()`, then
`GpRequest(...)` with `GpWrite()` or `GpRead()`, or `GpFileBlock(...)` with
`GpBlobPut()` or `GpBlobGet()`, and `GpUpdate(4)` once per frame until it
is not `GP_BUSY`; `GpResult()` gives `gpError`, `gpDetail` and `gpCount`.
That version writes and reads by itself, so it is not for use while GSEQ
plays.

`.GPARAM` is a small tool built on it:

```text
.gparam info                      firmware version, name, OPL3 banks
.gparam get 01 26 1               program 0, operator 1 total level
.gparam set 01 26 3F              set it to 3F (63), its quietest
.gparam put c:/opl3/mybank.wopl   upload a bank: the OPL3 engine plays it
.gparam save c:/opl3/now.wopl     download what the OPL3 engine plays
.gparam sbi c:/sbi/brass.sbi 3D   a .SBI instrument as program 61 (hex 3D)
.gparam sbi c:/sbi/kick.sbi drum 24   ... or as drum note 36 (hex 24)
.gparam get 00 40000 17           the MT-32's system area, 23 bytes
.gparam get 04 0 A                the name of ROM timbre A1 (area 04)
.gparam save mt32 c:/mt32/now.syx the MT-32's memory as DT1 messages
.gparam put mt32 c:/mt32/now.syx  ... and back in, checked whole first
.gparam get 10 8000 16            FluidSynth's effects (area 10, section 02)
.gparam save fx c:/golem/now.cfg  the effects as a SoundFont profile
.gparam put fx c:/golem/now.cfg   ... and back in: what FluidSynth plays
```

In area 00 the address is Roland's as one number: `a2 a1 a0` is
a2 x 4000 + a1 x 80 + a0 in hexadecimal, so the system area (`10 00 00`) is
40000, the patch memory (`05 00 00`) 14000 and memory timbre 1 (`08 00 00`)
20000, timbre 2 20100. Area 04 has ROM timbre *n* (A1-B64, then the rhythm
timbres) at *n* x 100.

Numbers are hexadecimal. A bank uploaded with `put` (up to 512K) stays until
another bank is chosen (`.golem bank`), also across songs. `save` makes room
for 128K: DMXOPL3, the bank the Golem starts with, is 116K as a WOPL file.

### 3.5 Reading MIDI: a keyboard on the Next

Two ways for a keyboard's MIDI to reach the Next, both read with the driver's
`READ`:

- **USB keyboard on the Golem.** `.golem set keys on` (and `.golem save` to
  keep it) makes the Golem send what is played to the Next as well, through the
  same UART as its replies. The Golem still plays it. Needs firmware
  golem-1.1.0 or later.
- **DIN keyboard on a joystick port**, through the MIDI IN of the adapter in
  `hardware/joystick-midi/`: `.golem output left` (or `right`); the driver then
  reads pin 9 of that port. No Pi needed.

`READ` gives raw bytes: the MIDI messages, possibly split across calls, with
running status and real-time bytes in between, and the Golem's replies mixed
in. The MIDI input library turns them into whole messages and drops the
replies. In ZX Basic:

```basic
#include "midiin.bas"                  ' with midiin.s and mt32_api.inc next to it
dim sysex(0 to 63) as ubyte
MiInit(@sysex(0),64)                   ' SysEx buffer and its size (0: none)
' ACQUIRE GOLEM.DRV (DriverCall(1), section 3.2)
do
    k=MiGet()                          ' one message per call, or MI_NONE
    if k=MI_SHORT then
        ' miStatus, miData1, miData2; miLength = 1, 2 or 3
    elseif k=MI_SYSEX then
        ' sysex(0 to miLength-1), F0 ... F7; miCut=1 if it did not fit
    elseif k=MI_FAILED then
        ' driver error in miError
    end if
loop
```

Call `MiGet` once per frame or more often: each call reads at most 16 bytes,
and at 31250 baud up to about 63 bytes arrive per 50 Hz frame. Real-time
messages (clock `F8`, start `FA`, active sensing `FE`…) come as one-byte
`MI_SHORT` messages; a DIN keyboard often sends `FE` every 300 ms. The Golem
does not forward real-time bytes from USB.

In assembler, include `midiin.s` after `mt32_api.inc`: `mi_init` (HL = 16-byte
receive buffer between `$4000` and `$FFFF`, DE = SysEx buffer, B = its size)
and `mi_get` (A = `MI_GET_NONE`, `MI_GET_SHORT` with the message in
`mi_message` and its length in B, or `MI_GET_SYSEX` with the length in B and
C = 1 if cut; carry and A = driver error). The source has the details.

`examples/midimon.bas` in the package is a MIDI monitor in ZX Basic: it
prints every message in hexadecimal until SPACE is pressed. The `.midimon`
dot command does the same from assembler (`src/dot/midimon.s`, which includes
`midiin.s`), ready to use.

## 4. Without the driver: the hardware by hand

Use the driver if you can: one `ACQUIRE` does all of this, picks the right
speed for every video mode and puts things back on `RELEASE`. Programs that
already drive a UART themselves (a MIDI program with its own joystick-port
code, say) can talk to the Golem directly instead. Five settings must be
right, and missing any one gives silence with no error.

| Where | What it does | For the Golem |
| --- | --- | --- |
| NextReg `$A0` | Which peripherals reach the Pi header pins | Bits 5 and 4 set (`OR $30`): the Pi UART on GPIO 14/15, the Next transmitting to the Pi. **Without it the bytes never leave the Next.** |
| NextReg `$0B` | Joystick port I/O mode | `0`. Otherwise the Pi UART goes to a joystick port instead of the header. |
| NextReg `$A2` | I²S input from the Pi | `$D2`, or the Golem plays and you don't hear it. |
| Port `$153B` | Which UART ports `$133B`–`$163B` talk to | Bit 6 set: the Pi UART (clear: the ESP's). |
| Port `$143B` (write) | Baud prescaler of the selected UART | The value for 31250 baud in the current video timing (below). |

The prescaler is the system clock divided by 31250, and the clock depends on
the video timing, NextReg `$11` bits 2–0. With a fixed value, some modes are
a few percent off and the Golem reads garbage:

| `$11` & 7 | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Prescaler | 896 | 914 | 943 | 960 | 992 | 1024 | 1056 | 864 |

### 4.1 Setting up (assembler)

```asm
        ld bc,$243B             ; NextReg $A0 |= $30: read, modify, write
        ld a,$A0
        out (c),a
        inc b                   ; $253B
        in a,(c)
        or $30
        out (c),a
        nextreg $0B,0           ; no joystick routing
        nextreg $A2,$D2         ; the Golem's sound into the Next

        dec b                   ; $243B: video timing
        ld a,$11
        out (c),a
        inc b
        in a,(c)
        and 7
        add a,a
        ld e,a
        ld d,0
        ld hl,baud_31250
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)               ; DE = prescaler

        ld bc,$153B
        ld a,$50                ; bit 6: Pi UART; bit 4: write prescaler bits 16-14 (0)
        out (c),a
        ld bc,$143B
        ld a,e
        and $7F
        out (c),a               ; prescaler bits 6-0
        ld a,d
        rl e
        rla
        or $80
        out (c),a               ; prescaler bits 13-7, bit 7 set
        ld bc,$163B
        ld a,$98                ; reset the FIFOs, 8N1
        out (c),a
        ld a,$18
        out (c),a
        ret

baud_31250:
        dw 896,914,943,960,992,1024,1056,864
```

### 4.2 Sending and receiving

```asm
; A = byte to send
send_byte:
        ld bc,$153B
        ld e,a
        ld a,$40                ; Pi UART again: someone may have chosen the ESP
        out (c),a               ; (bit 4 clear: the prescaler is not touched)
        ld bc,$133B
.wait:  in a,(c)                ; status: bit 1 = TX FIFO full
        and 2
        jr nz,.wait
        out (c),e
        ret

; Carry set and A = byte if one has arrived
receive_byte:
        ld bc,$133B
        in a,(c)                ; status: bit 0 = RX data available
        rra
        ret nc
        ld bc,$143B
        in a,(c)
        scf
        ret
```

The Golem answers control requests (section 3.3) and, with
`.golem set keys on`, forwards what is played on its USB keyboard, over the
same UART.

### 4.3 A quick test from NextBASIC

Sends middle C on channel 1 for a second (channel 2, 145 and 129 instead of
144 and 128, with the MT-32 engine):

```
10 REG 160,%REG 160|48: REG 11,0: REG 162,210
20 LET t=%REG 17&7: RESTORE 100: FOR i=0 TO t: READ p: NEXT i
30 OUT 5435,80: OUT 5179,p-INT (p/128)*128: OUT 5179,INT (p/128)+128
40 OUT 5691,152: OUT 5691,24
50 OUT 4923,144: OUT 4923,60: OUT 4923,100
60 PAUSE 50: OUT 4923,128: OUT 4923,60: OUT 4923,0
100 DATA 896,914,943,960,992,1024,1056,864
```

The ports in decimal: `$133B` = 4923, `$143B` = 5179, `$153B` = 5435,
`$163B` = 5691. A note this short needs no waiting for the FIFO.

### 4.4 Leave things as you found them

Other programs may use the ESP UART, `$A0` or a joystick port. On exit, put
back the values you read: the driver restores `$A0`, the UART selection and
the frame, and leaves `$A2` at `$D2` so a keyboard on the Pi keeps sounding.

## 5. Memory map summary

| What | Where | Note |
| --- | --- | --- |
| `GOLEM.DRV` | NextZXOS driver area | Installed with `.install`; costs your program nothing |
| GSEQ library bank | Any 8K bank, mapped in its slot (2–7) only during calls | Load the `.BIN` built for that slot |
| Music | Any 8K banks, read through the data window slot | Several songs may share banks (offset in `GsOpen`) |
| Output buffer, key table | Inside the library bank (bank version) or yours (`gseq.s`) | Key table: 2048 bytes, optional |
| Messages for the driver | `$4000`–`$FFFF` | Not in the library slot or the data window |

## 6. Common problems

| Symptom | Cause |
| --- | --- |
| `GS_ERR_LIBRARY` at `GsInit` | The library bank is not loaded, or it was built for another slot than the one given to `GsSetLibrary`. |
| `GS_ERR_CHECKSUM` at `GsOpen` | The `.GSQ` did not load completely, or the bank table lists the wrong banks. |
| `GS_ERR_DRIVER` | `GOLEM.DRV` not installed, or not acquired before `GsStart`. |
| ACQUIRE fails with "busy" | Another program, or your own earlier run, has not released the driver. Uninstall and install it again, or restart. |
| Music stops or slows during long SysEx | Budget too low or `GsPump` called too rarely: use budget 4, or call more often. |
| Pause leaves a note hanging on a real MT-32 | Not with GSEQ (it lowers the volume); check that your own code does not pause by sending only CC120. |
| A crash right after a library call | The stack, the interrupt routine or a buffer is in the library slot or the data window. |
| Your own UART code reaches nothing, but `.golem note` plays | NextReg `$A0` bits 5–4 are clear: the driver restores `$A0` on `RELEASE`, so set it yourself (section 4). The baud and `$A2` do survive the driver, which hides the problem. |
| Notes from a previous run sound when the next song starts | The Next was reset or switched off mid-song. With firmware golem-1.4.0 and GSEQ (or your own `FE`, section 3.3) the Golem silences them 330 ms after the reset; with older firmware, `GsStart` cleans the synth. |
