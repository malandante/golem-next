"""Checks MT32ED.NEX's screens and keys in a Z80 simulator (mt32ed_sim.UINext).

The whole program runs from its start: the screen set up, the MT-32's state
read from a model of the Golem (gparam_model.py) with a progress bar, then the
parts and system screens driven by the keyboard. The checks read the tilemap
(text and colours) and what reached the Golem.

Checks: the state shown as read; moving (cursor keys and Q A O P); a value
changed with SYMBOL SHIFT + K / J, written and marked changed; a part's timbre
stepped (the part reloads it); the listening keys (note on and off on the
part's channel, the octave); the system screen; quitting (N, then Y: driver
released, banks freed, reset); without GOLEM.DRV (offline); a Golem that does
not answer (writes only).

    python3 tools/ci/test_mt32ed_ui.py --sjasmplus /tmp/sjasmplus/sjasmplus --skoolkit /tmp/skoolkit
    ... --screenshots DIR      also writes PNGs of the screens (640 x 512)
"""
import argparse, re, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--sjasmplus", default="sjasmplus")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--screenshots", type=Path)
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
args = ap.parse_args()
sys.path.insert(0, args.skoolkit)
sys.path.insert(0, str(Path(__file__).resolve().parent))
from gparam_model import ModelGolem  # noqa: E402
from mt32ed_sim import UINext, demo_state  # noqa: E402
from gparam_model import rom_timbre  # noqa: E402

PAIR_VALUE, PAIR_SEL, PAIR_CHG, PAIR_SELCHG = 2, 3, 4, 8


def build():
    with tempfile.TemporaryDirectory() as t:
        t = Path(t)
        r = subprocess.run([args.sjasmplus, "--zxnext", "--nologo", "--msg=war", "--sym=o.sym",
                            str(args.repo / "src/apps/mt32ed/main.s")], cwd=t, capture_output=True, text=True)
        if r.returncode:
            sys.exit(r.stdout + r.stderr)
        img = (t / "mt32ed.bin").read_bytes()
        nex = (t / "MT32ED.NEX").read_bytes()
        sym = {}
        for line in (t / "o.sym").read_text().splitlines():
            m = re.match(r"(\S+):\s+EQU\s+0x([0-9A-F]+)", line)
            if m:
                sym[m.group(1).lower()] = int(m.group(2), 16)
    return img, sym, nex


fails = 0


def check(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


def shot(nx, name):
    if args.screenshots:
        args.screenshots.mkdir(parents=True, exist_ok=True)
        nx.render(args.screenshots / f"{name}.png")


def margins(nx, name):
    """The text of the page between columns 2 and 77: two blank columns each
    side (Javier, 24 November 2026: the page should look centred)."""
    rows = [r for r in nx.text() if r.strip() and not set(r.strip()) <= set("-#")]
    left = min(len(r) - len(r.lstrip()) for r in rows)
    right = max(len(r.rstrip()) - 1 for r in rows)
    check(left == 2 and right == 77, f"{name}: the text from column {left} to {right}")


def has(nx, row, text):
    return text in nx.text()[row]


img, sym, nex = build()
rom = (Path(args.skoolkit) / "skoolkit/resources/48.rom").read_bytes()
check(nex[:4] == b"Next" and len(nex) > 512 + len(img) // 2, f"MT32ED.NEX built ({len(nex)} bytes, code {len(img)})")


def machine(golem, seed=1):
    return UINext(img, sym, golem, seed, rom)


# --- With a Golem ------------------------------------------------------------
golem = ModelGolem()
golem.rom_count = 158
demo_state(golem)
nx = machine(golem)
nx.run(40)
shot(nx, "1-reading")
check(has(nx, 13, "Reading the MT-32's state") and "#" in nx.text()[16], "reading: a progress bar")
nx.run(900)
shot(nx, "2-parts")
t = nx.text()
check(t[3].startswith("  PART  CH  TIMBRE") and "Golem: CM-32L ROMs" in t[0], "the parts screen, CM-32L ROMs seen")
check("3   4  I02 TorchLead           90   L2   +0    +3     2  POLY1   ON     4" in t[6],
      "part 3 as read: channel, memory timbre and its name, level, pan, key, fine, bend, assign, reverb, reserve")
margins(nx, "parts")
check("A49 ROM 048" in t[4] and "Rhythm set-up" in t[12], "a ROM timbre's name read from area 04; the rhythm part")
check(nx.pair_at(4, 9) == PAIR_SEL and "Channel 1: 2" in t[14], "the cursor on part 1's channel, its help line")
check("reverb HALL" in t[17] and "440.0 Hz" in t[17], "the system's line")

nx.press("CAPS", "6")
nx.press("A")
nx.press("CAPS", "8")
nx.press("P")
check(nx.pair_at(6, 35) == PAIR_SEL and "Level: 90" in nx.text()[14], "CAPS+6, A, CAPS+8, P: on part 3's level")
golem.mt32_writes.clear()
nx.press("SYM", "J")
nx.press("SYM", "J")
check(golem.mt32mem[0x0C000 + 32 + 8] == 88 and [w[0] for w in golem.mt32_writes] == [0x0C028] * 2,
      "SYM+J twice: level 88 written to the Golem")
t = nx.text()
check("88" in t[6] and nx.pair_at(6, 35) == PAIR_SELCHG and "1 changed" in t[0], "shown changed, counted in the title")
nx.press("SYM", "CAPS", "K")
check(golem.mt32mem[0x0C028] == 98, "CAPS+SYM+K: +10")
nx.press("SYM", "CAPS", "K")
check(golem.mt32mem[0x0C028] == 100, "the top of the range: 100")

# ENTER on a value: typed as it is shown (25 November 2026)
check("ENTER: type it" in nx.text()[14], "a number's help line: ENTER types it")
nx.press("ENTER")
check("Type the value as shown" in nx.text()[31], "ENTER on the level: typing")
nx.press("4")
nx.press("2")
shot(nx, "3b-typing")
check("42_" in nx.text()[6] and golem.mt32mem[0x0C028] == 100, "what is typed shown in the field, nothing sent yet")
golem.mt32_writes.clear()
nx.press("ENTER")
check(golem.mt32mem[0x0C028] == 42 and golem.mt32_writes == [(0x0C028, [42])] and "Level: 42" in nx.text()[14],
      "ENTER: level 42 written once")
for k in ("ENTER", "2", "0", "0", "ENTER"):
    nx.press(k)
check(golem.mt32mem[0x0C028] == 42 and "not one of its values" in nx.text()[31], "200: refused, and said so")
for k in ("ENTER", "9"):
    nx.press(k)
nx.press("CAPS", "1")
check(golem.mt32mem[0x0C028] == 42 and "42" in nx.text()[6], "EDIT while typing: left as it was")
nx.press("P")
for k in ("ENTER", "R", "3", "ENTER"):
    nx.press(k)
check(golem.mt32mem[0x0C029] == 4 and "R3" in nx.text()[6], "the pan typed as shown: R3")
for k in ("ENTER", "0", "ENTER"):
    nx.press(k)
check(golem.mt32mem[0x0C029] == 7, "pan 0: the centre")
margins(nx, "parts, after typing")
nx.press("O")

nx.press("O")
golem.mt32_writes.clear()
nx.press("SYM", "K")
t = nx.text()
check(golem.mt32mem[0x0C020] == 2 and golem.mt32mem[0x0C021] == 2 and "I03 LowPluck" in t[6],
      "SYM+K on part 3's timbre: I03, its name shown")
margins(nx, "parts, the help line of a timbre")
check(golem.mt32_writes[0] == (0x0C020, [2, 2]) and nx.mirror(2)[2 * 246:3 * 246] ==
      [golem.mt32mem[0x20000 + 2 * 256 + i] for i in range(246)], "written as group and number; the part reloaded it")
shot(nx, "3-changed")

midi = len(nx.midi)
nx.run(3, ["C"])
on = nx.midi[midi:]
shot(nx, "4-note")
check(on == [0x93, 64, 100] and nx.pair_at(23, 9) == 11 and nx.pair_at(23, 6) == 9, "C held: note on E4 on part 3's channel, key lit")
nx.run(3)
check(nx.midi[midi + 3:] == [0x83, 64, 0], "let go: note off")

# A MIDI keyboard on the Pi (USB, channel 1): `keys` on, sent on to the part
check(golem.params[4] == 1, "the editor turned the Golem's keys setting on")
midi = len(nx.midi)
golem.usb([0x90, 62, 90])
nx.run(2)
shot(nx, "4b-midi-keyboard")
check(nx.midi[midi:] == [0x93, 62, 90] and nx.pair_at(23, 6) == 11,
      "the keyboard's D4 (channel 1) sent on to part 3's channel 4, its key lit")
golem.usb([0xC0, 5, 0xB0, 64, 127, 0x80, 62, 64])
nx.run(2)
check(nx.midi[midi + 3:] == [0xB3, 64, 127, 0x83, 62, 64] and nx.pair_at(23, 6) == 9,
      "its program change not passed on; the pedal and the note off are, the key dark again")
golem.usb([0x90, 64, 100])
nx.run(2)
nx.press("CAPS", "6")                       # part 4 now
midi = len(nx.midi)
golem.usb([0x90, 64, 0])
nx.run(2)
check(nx.midi[midi:] == [0x83, 64, 0], "a note on velocity 0 lets go on the channel its note on went to")
golem.usb([0x95, 60, 80])
nx.run(2)
check(nx.midi[midi + 3:] == [0x94, 60, 80], "any channel the keyboard sends on: to the part")
nx.press("CAPS", "7")
nx.press("CAPS", "7")
nx.press("CAPS", "7")                       # part 1, channel 2
midi = len(nx.midi)
golem.usb([0x91, 67, 80])
nx.run(2)
check(nx.midi[midi:] == [] and nx.pair_at(23, 15) == 11,
      "on the part's own channel: the Golem played it, nothing sent; the key lit")
golem.usb([0x81, 67, 0, 0x85, 60, 0])
nx.run(2)
check(nx.midi[midi:] == [0x84, 60, 0], "and the other note let go where it went")
nx.press("CAPS", "6")
nx.press("CAPS", "6")                       # back to part 3
midi = len(nx.midi)
nx.run(3, ["C", "H", "M"])
chord = nx.midi[midi:]
check(sorted(chord[1::3]) == [64, 68, 71] and all(nx.pair_at(r, c) == 11 for r, c in [(23, 9), (21, 16), (23, 21)]),
      "C H M held: the chord E G# B, three notes on, three keys lit")
nx.run(3)
nx.press("SYM", "P")
midi = len(nx.midi)
nx.run(3, ["Z"])
nx.run(3)
check(nx.midi[midi:] == [0x93, 72, 100, 0x83, 72, 0] and "octave 5" in nx.text()[22], "SYM+P: octave 5, Z plays C5")
midi = len(nx.midi)
nx.run(3, ["SYM", "H"])
nx.run(3)
check(len(nx.midi) == midi, "SYMBOL SHIFT held: H is not a note")

# The timbre browser, from part 3's timbre (I03)
frames = nx.frames
nx.press("ENTER", gap=1)
while nx.mem[nx.sym["ed_tnamed"] + 7] != 0xFF or nx.byte("ui_present"):
    nx.run(1)
names_frames = nx.frames - frames
nx.run(15)
shot(nx, "5-browser")
margins(nx, "browser")
t = nx.text()
check("TIMBRE" in t[1] and nx.pair_at(1, 11) == 6 and nx.pair_at(3, 42) == 6 and "for part 3" in t[3],
      f"ENTER on a timbre: the browser, group I lit, for part 3 (the 64 names read: {names_frames} frames)")
check(t[6].startswith("  I03 LowPluck") and nx.pair_at(6, 2) == PAIR_SEL and t[4].startswith("  I01 CaveDrone")
      and "I17" in t[4] and "I64" in t[19], "the 64 memory timbres in four columns, the cursor on I03")
nx.press("CAPS", "6")
check((golem.mt32mem[0x0C020], golem.mt32mem[0x0C021]) == (2, 3)
      and nx.pair_at(7, 2) == PAIR_SEL, "down: I04 given to part 3 at once")
midi = len(nx.midi)
nx.run(3, ["C"])
nx.run(3)
check(nx.midi[midi:midi + 3] == [0x93, 76, 100], "the keys play it (octave 5 still)")
nx.press("1", gap=400)                      # the names of group A: 64 reads
t = nx.text()
check((golem.mt32mem[0x0C020], golem.mt32mem[0x0C021]) == (0, 3) and "A04 ROM 003" in t[7]
      and nx.pair_at(3, 2) == 6, "1: group A, A04")
nx.press("CAPS", "5")
check((golem.mt32mem[0x0C020], golem.mt32mem[0x0C021]) == (0, 3), "left past the edge of group A: nothing")
nx.press("CAPS", "1")
t = nx.text()
check((golem.mt32mem[0x0C020], golem.mt32mem[0x0C021]) == (2, 2) and "I03 LowPluck" in t[6]
      and nx.pair_at(6, 12) == PAIR_SELCHG, "EDIT: back as it was, on the parts screen")
nx.press("ENTER")
nx.press("CAPS", "8")
check((golem.mt32mem[0x0C020], golem.mt32mem[0x0C021]) == (2, 18), "right: I19")
nx.press("ENTER")
check("I19" in nx.text()[6] and "PART  CH" in nx.text()[3], "ENTER: kept")

for _ in range(4):
    nx.press("CAPS", "1", gap=500)          # timbre, partial, rhythm (its names read), system
shot(nx, "6-system")
margins(nx, "system")
t = nx.text()
check("REVERB" in t[4] and "SYSTEM" in t[1] and nx.pair_at(1, 43) == 6 and "Reverb mode: HALL" in t[14],
      "EDIT: the system screen")
check("CM-32L" in t[8], "the ROM set shown")
nx.press("SYM", "K")
check(golem.mt32mem[0x40001] == 2 and "PLATE" in nx.text()[4], "reverb mode to PLATE")
for _ in range(4):
    nx.press("CAPS", "6")
nx.press("SYM", "J")
t = nx.text()
check(golem.mt32mem[0x40004] == 5 and "total 31/32" in t[12], "partial reserve of part 1: 5, total 31")
for _ in range(2):
    nx.press("CAPS", "1", gap=300)          # system, files (the used timbres read for its size): parts
check("PART  CH" in nx.text()[3] and nx.pair_at(6, 12) == PAIR_SELCHG, "EDIT again: the parts screen, its cursor kept")

# The mouse: on part 5's level, the wheel, a drag, a tab
nx.run(2)
nx.mouse[0] += 10
nx.run(2)
check(nx.pointer() == (170, 128), "the mouse moves the pointer")
nx.at_cell(8, 34)
nx.click()
t = nx.text()
check(nx.pair_at(8, 35) == PAIR_SEL and "Level: 80" in t[14] and "LISTEN   part 5" in t[21], "a click: part 5's level")
nx.wheel(-2)                                # up: the Kempston counter goes down
check(golem.mt32mem[0x0C000 + 4 * 16 + 8] == 82, "the wheel up two: 82")
nx.wheel(1)
check(golem.mt32mem[0x0C000 + 4 * 16 + 8] == 81, "down one: 81")
nx.mouse[2] &= ~2
nx.run(2)
nx.mouse[1] += 8
nx.run(3)
nx.mouse[2] |= 2
nx.run(10)
check(golem.mt32mem[0x0C000 + 4 * 16 + 8] == 83, "dragged up 8 pixels: 83")
midi = len(nx.midi)
nx.at_cell(23, 9)                           # the piano's E
nx.mouse[2] &= ~2
nx.run(3)
check(nx.midi[midi:] == [0x95, 76, 100] and nx.pair_at(23, 9) == 11, "held on the piano's E: part 5 plays E5 (octave 5), the key lit")
nx.at_cell(22, 6)                           # dragged onto D#: the note stays E
nx.mouse[2] |= 2
nx.run(3)
check(nx.midi[midi + 3:] == [0x85, 76, 0] and nx.pair_at(23, 9) == 9, "let go: note off")
nx.at_cell(21, 16)
nx.click(frames=3, gap=3)
check(nx.midi[-6:] == [0x95, 80, 100, 0x85, 80, 0], "a click on G#: G#5")
nx.at_cell(6, 13)
nx.click()
check(nx.pair_at(6, 12) == PAIR_SELCHG, "a click on part 3's timbre")
nx.at_cell(1, 44)
nx.click(gap=60)
check("REVERB" in nx.text()[4], "a click on SYSTEM's tab")
nx.at_cell(1, 3)
nx.click(gap=60)
check("PART  CH" in nx.text()[3] and nx.pair_at(6, 12) == PAIR_SELCHG, "and on PARTS': back on part 3's timbre")

# The timbre screens: part 3 plays I19 (memory)
TM = 0x20000 + 18 * 256
nx.press("CAPS", "1", gap=60)
t = nx.text()
shot(nx, "7-timbre")
margins(nx, "timbre")
check("Part 3: I19" in t[3] and "a ROM preset" not in t[3] and "TIMBRE" in t[1] and nx.pair_at(1, 11) == 6,
      "EDIT: the timbre screen, part 3's memory timbre I19")
nx.press("ENTER")
for ch in "DUNGEON":
    nx.press(ch)
check("DUNGEON_" in nx.text()[5] and "Type;" in nx.text()[31], "ENTER on the name: typing it")
nx.press("ENTER")
check(bytes(golem.mt32mem[TM + i] for i in range(10)) == b"DUNGEON   " and "I19 DUNGEON" in nx.text()[3],
      "ENTER: the name written, padded with spaces")
mute = golem.mt32mem[TM + 0x0C]
nx.press("2")
check(golem.mt32mem[TM + 0x0C] == mute ^ 2, "2: partial 2 switched")
nx.press("CAPS", "1", gap=60)
nx.press("3")
off = 0x0E + 2 * 0x3A
before = golem.mt32mem[TM + off]
nx.press("SYM", "K")
t = nx.text()
shot(nx, "8-partial")
margins(nx, "partial")
check("PARTIAL 3 of 4" in t[3] and golem.mt32mem[TM + off] == before + 1
      and golem.mt32mem[0x10000 + 2 * 246 + off] == before + 1, "partial 3's pitch up: in I19 and in part 3's timbre")
check(nx.pair_at(5, 17) in (PAIR_SELCHG,), "shown changed")
nx.press("ENTER")
nx.press("C")
nx.press("SYM", "3")
nx.press("5")
nx.press("ENTER")
check(golem.mt32mem[TM + off] == 49, "the coarse pitch typed as a note: C#5 (SYM+3 the sharp)")
nx.press("CAPS", "6")
nx.press("CAPS", "6")
for k in ("ENTER", "1", ("SYM", "V"), "4", "ENTER"):
    nx.press(*(k if isinstance(k, tuple) else (k,)))
check(golem.mt32mem[TM + off + 2] == 5 and "1/4" in nx.text()[7], "the keyfollow typed from its list: 1/4")

# Partials copied and swapped (25 November 2026)
def partial(p, base=TM):
    return [golem.mt32mem[base + 0x0E + p * 0x3A + i] for i in range(0x3A)]


p3 = partial(2)
golem.mt32_writes.clear()
nx.press("SYM", "1", gap=60)                # two writes: I19 and part 3's timbre
check(partial(0) == p3 and partial(0, 0x10000 + 2 * 246) == p3 and golem.mt32_writes[0] == (TM + 0x0E, p3),
      "SYM+1: partial 3 copied onto partial 1, in I19 and in part 3's timbre, one write")
shot(nx, "8b-partial-copied")
check("Partial 3 copied onto partial 1" in nx.text()[31] and "PARTIAL 3 of 4" in nx.text()[3], "said; still on partial 3")
nx.press("2")                                       # partial 2 made different from 3
nx.press("SYM", "K", gap=40)
nx.press("3")
p2 = partial(1)
nx.press("SYM", "X")
check("Swap partial 3 with which one?" in nx.text()[31], "SYM+X asks which")
nx.press("2", gap=100)
check(p2 != p3 and partial(1) == p3 and partial(2) == p2 and "Swapped partials 3 and 2" in nx.text()[31]
      and "PARTIAL 3 of 4" in nx.text()[3], "2: partials 3 and 2 swapped; the 2 still held not taken as a key")
nx.press("SYM", "X")
nx.press("N")
check(partial(1) == p3 and "Swap" not in nx.text()[31], "SYM+X, N: nothing swapped")
margins(nx, "partial, after copying")

# Rhythm: the keys from 35, each played when the cursor reaches it
nx.press("CAPS", "1", gap=60)
t = nx.text()
check("KEY" in t[3] and t[4].strip().startswith("B1    35"), "EDIT: the rhythm screen from key 35")
midi = len(nx.midi)
nx.press("CAPS", "6")
check(nx.midi[midi:] == [0x99, 36, 100, 0x89, 36, 0], "down: key 36 played on channel 10")
for _ in range(20):
    nx.press("CAPS", "6")
t = nx.text()
check(t[4].strip().startswith("C2    36") and "more above" in t[4], "past the bottom: it scrolls")
nx.press("CAPS", "8")
nx.press("SYM", "J")
check(golem.mt32mem[0x0C090 + (56 - 24) * 4 + 1] == 99, "key 56's level down to 99")
shot(nx, "9-rhythm")
margins(nx, "rhythm")

# Files
nx.press("CAPS", "1", gap=60)
nx.press("CAPS", "1", gap=60)
t = nx.text()
check("FILES" in t[4] and "SONG.SYX" in t[6], "EDIT twice: the files screen, SONG.SYX")
nx.press("ENTER")
for ch in ["DEL"] * 4 + list("TEST"):
    if ch == "DEL":
        nx.press("CAPS", "0")
    else:
        nx.press(ch)
nx.press("ENTER")
check("TEST.SYX" in nx.text()[6], "the name typed: TEST")
for _ in range(3):
    nx.press("CAPS", "6")
nx.press("ENTER", gap=60)
t = nx.text()
shot(nx, "10-files")
margins(nx, "files")
msgs = nx.files.get("TEST.SYX")
check(msgs is not None and msgs[:5] == bytes([0xF0, 0x41, 0x10, 0x16, 0x12]) and "Saved TEST.SYX" in t[31]
      and "TEST.SYX" in t[0] and "changed" not in t[0], "SAVE: TEST.SYX written; the title names it, nothing changed")
nx.press("ENTER")
check("write over it?" in nx.text()[31], "SAVE again: asks before writing over")
nx.press("Y", gap=60)
check("Saved TEST.SYX" in nx.text()[31], "Y: saved")
nx.press("CAPS", "7")
nx.press("CAPS", "7")
nx.press("SYM", "K")
nx.press("CAPS", "6")
nx.press("CAPS", "6")
nx.press("ENTER", gap=60)
check(nx.files.get("TEST.MID", b"")[:4] == b"MThd", "format .MID: TEST.MID written")
nx.press("CAPS", "8")
f0 = nx.frames
nx.press("ENTER", gap=0)
progress = set()
while "Loaded" not in nx.text()[31] and nx.frames - f0 < 3000:
    nx.run(10)
    m = re.search(r"Loading TEST\.SYX: (\d+) bytes sent", nx.text()[31])
    if m:
        progress.add(int(m.group(1)))
check("Loaded TEST.SYX" in nx.text()[31], f"LOAD: TEST.SYX loaded ({nx.frames - f0} frames)")
size = len(nx.files["TEST.SYX"])
check(len(progress) > 2 and max(progress) <= size, f"while loading: the bytes sent shown ({sorted(progress)[:3]}... of {size})")

# SYM+C: part 1 plays a ROM preset; copied to the first free memory timbre (I05)
nx.press("CAPS", "1", gap=60)
nx.press("CAPS", "7")
nx.press("CAPS", "7")
nx.press("CAPS", "1", gap=60)
t = nx.text()
check("Part 1: A49" in t[3] and "a ROM preset" in t[3], "part 1's ROM preset: shown only")
nx.press("SYM", "J")
check("Error $50" in nx.text()[31], "a change refused")
nx.press("SYM", "C", gap=60)
t = nx.text()
check((golem.mt32mem[0x0C000], golem.mt32mem[0x0C001]) == (2, 4) and "Copied to I05" in t[31]
      and [golem.mt32mem[0x20000 + 4 * 256 + i] for i in range(246)] == rom_timbre(48)[:246]
      and "Part 1: I05" in t[3], "SYM+C: copied to I05, part 1 plays it")
for _ in range(5):
    nx.press("CAPS", "1", gap=60)
check("PART  CH" in nx.text()[3], "EDIT round: the parts screen")

# The ROM set
for _ in range(4):
    nx.press("CAPS", "1", gap=500)          # timbre, partial, rhythm (its names read), system
nx.press("CAPS", "7")
nx.press("CAPS", "7")
check("ROM set: CM-32L" in nx.text()[14], "on the ROM set")
frames = len(golem.frames)
nx.press("SYM", "J")
check("Change to NEW MT-32?" in nx.text()[31], "SYM+J: asks first")
nx.press("N")
check(len(golem.frames) == frames and golem.settings[0x21] == 2, "N: nothing sent")
nx.press("SYM", "J")
nx.press("Y", frames=3, gap=900)
t = nx.text()
shot(nx, "7-new-roms")
check(golem.settings[0x21] == 1 and "Golem: MT-32 ROMs" in t[0] and "NEW MT-32" in t[8]
      and "changed" not in t[0], "Y: SET_ROM, the state read again, MT-32 mode")
check(nx.mirror(1)[0] == 0 and nx.mirror(0)[0x0D] == 1, "the mirror is the restarted MT-32's")
golem.roms = {1}
nx.press("SYM", "K")
nx.press("Y", frames=3, gap=30)
check(golem.settings[0x21] == 1 and "Error $05: the Golem does not have that" in nx.text()[31],
      "ROMs the Golem does not have: its error said")

nx.press("SYM", "Q")
check("Quit MT32ED?" in nx.text()[31], "SYM+Q asks")
nx.press("N")
check("Quit" not in nx.text()[31] and not nx.reset, "N: back")
nx.press("SYM", "Q")
nx.press("Y")
check(nx.reset and nx.released and not nx.banks, "Y: driver released, banks freed, reset")
check(golem.params[4] == 0, "the Golem's keys setting put back as it was")

# --- Without GOLEM.DRV -------------------------------------------------------
golem = ModelGolem()
nx = machine(golem, 2)
nx.no_driver = True
nx.run(20)
t = nx.text()
shot(nx, "8-offline")
check("No Golem: offline" in t[0] and "No GOLEM.DRV" in t[31] and len(nx.banks) == 5, "offline: said, banks allocated")
nx.press("SYM", "K")
nx.run(3, ["C"])
check(not nx.midi and not golem.frames and "1 changed" in nx.text()[0], "offline: edits the mirror, sends nothing")

# --- A firmware without SET_PARAM: no MIDI keyboard, the rest the same ---------
golem = ModelGolem()
golem.set_param = False
demo_state(golem)
nx = machine(golem, 4)
nx.run(900)
check("PART  CH  TIMBRE" in nx.text()[3] and golem.params[4] == 0 and not nx.byte("mk_on"),
      "a firmware without SET_PARAM: the editor starts, the keyboard not read")

# --- A Golem that does not answer ----------------------------------------------
golem = ModelGolem()
golem.silent = True
nx = machine(golem, 3)
nx.run(80)
t = nx.text()
check("did not answer" in t[31], "no answer: said")
nx.press("SYM", "K")
check(golem.frames and golem.frames[-1][7] == 0x08, "no answer: changes still sent")

print("all passed" if not fails else f"{fails} failed")
sys.exit(1 if fails else 0)
