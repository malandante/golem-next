"""Checks .golem set (firmware SET_PARAM) in a Z80 simulator.

1. parse_command accepts `set volume|fx|channels|thru|keys|loud`, `bank`,
   `patch`, `cartridge [value]` and `channel <1-16> [engine|default]` (any case),
   setting golem_command = SET_PARAM, golem_value = parameter and
   golem_value2 = value (7F without one), and rejects near misses.
2. send_golem_control sends F0 7D 47 4C 4D 01 tt 05 pp vv F7 and accepts the
   firmware's READY (parameter, value); a READY with another parameter or
   value is ignored, except that a query accepts any value.
3. The confirmation prints "Golem: <parameter> <value>".
4. The one-line usage names every command and points to `.guide golem`.
5. `save` and `save clear` set SAVE 00/01; the other Golem control commands,
   which now share one ending, still set their command and mode, and
   `engine opl3` selects engine 2, `engine minisynth` 3, `engine dx7` 4 and
   `engine drums` 5.
6. `.golem status` names the OPL3 engine and, with it active, asks for the bank;
   the same for MiniSynth and its patch, and for DX7 its cartridge (if there
   is one) and patch.
6b. `.golem audio [next|jack|hdmi]` parses (7F without a word) and
   golem_audio asks for the route (SET_PARAM 9 7F), sets only a different
   one, prints the route and ends with the restart message after a change.
7. `play FILE BANK` keeps the bank (0-127) for play and rejects near misses;
   before playing, select_engine sends SET_PARAM 5 with it, and nothing
   without one.
8. The file is 8K plus the overlay; load_overlay reads it whole into the
   work bank (M_GETHANDLE, F_READ) and fails on a short file or no handle.

    python3 tools/ci/test_golem_set.py --sjasmplus /tmp/sjasmplus/sjasmplus --skoolkit /tmp/skoolkit
"""
import argparse, re, shutil, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--sjasmplus", default="sjasmplus")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
args = ap.parse_args()
sys.path.insert(0, args.skoolkit)
from skoolkit.simulator import Simulator
from skoolkit import simutils as su

REPO = args.repo
ORG = 0x8000
CMDLINE = 0xC000
RET = 0x7000
FN_WRITE, FN_READ = 0x02, 0x06
MAX_READ = 16
CMD_SET = 9
CMD_SAVE = 10
SET_PARAM = 0x05
SAVE = 0x06
HEADER = bytes([0xF0, 0x7D, 0x47, 0x4C, 0x4D, 0x01])

with tempfile.TemporaryDirectory() as t:
    t = Path(t); shutil.copytree(REPO / "src", t / "src"); shutil.copytree(REPO / "include", t / "include")
    for f in (t / "src").rglob("*.s"):
        f.write_text(re.sub(r"(?m)^(\s*)opt zxnext", r"\1; opt zxnext", f.read_text()))
    f = t / "src/dot/golem_cli.s"
    f.write_text(f.read_text().replace("        org $2000", f"        org ${ORG:04x}", 1))
    subprocess.run([args.sjasmplus, "--zxnext", "--nologo", "--msg=war", "--raw=o.bin", "--sym=o.sym", "golem.s"],
                   cwd=t / "src/dot", check=True, capture_output=True)
    img = (t / "src/dot/o.bin").read_bytes()
    sym = {}
    for line in (t / "src/dot/o.sym").read_text().splitlines():
        m = re.match(r"(\S+):\s+EQU\s+0x([0-9A-F]+)", line)
        if m: sym[m.group(1).lower()] = int(m.group(2), 16)


class Ports:
    def read_port(self, regs, port): return 0xFF  # no key pressed
    def write_port(self, regs, port, value, t=0): pass


call_printed = []


def call(entry, mem, regs=None, replies=b""):
    """Runs entry until it returns; rst $08 driver calls are served here.
    replies: the bytes to read, or a list of them, one per write (for
    several exchanges, each answer only after its request)."""
    queued = list(replies) if isinstance(replies, list) else []
    if queued:
        replies = b""
    mem[0x0008] = 0xC9
    mem[0x0010] = 0xC9
    del call_printed[:]
    sim = Simulator(mem); sim.set_tracer(Ports())
    r = sim.registers
    for k, v in (regs or {}).items(): r[k] = v
    r[su.SP] = 0xF000 - 2; mem[0xEFFE], mem[0xEFFF] = RET & 255, RET >> 8
    r[su.PC] = entry
    written, pending, steps = bytearray(), bytearray(replies), 0
    while r[su.PC] != RET:
        if r[su.PC] == 0x0010:
            call_printed.append(r[su.A])
        if r[su.PC] == 0x0008:
            sp = r[su.SP]; ret = mem[sp] + 256 * mem[sp + 1]
            ret += 1  # skip the M_DRVAPI byte
            mem[sp], mem[sp + 1] = ret & 255, ret >> 8
            hl = r[su.H] * 256 + r[su.L]; de = r[su.D] * 256 + r[su.E]
            if r[su.B] == FN_WRITE:
                written += bytes(mem[hl:hl + de])
                if queued and bytes(mem[hl:hl + de]).endswith(b"\xf7"):
                    pending += queued.pop(0)
                r[su.B], r[su.C] = de >> 8, de & 255
                hl += de; r[su.H], r[su.L] = hl >> 8, hl & 255; r[su.D] = r[su.E] = 0
            elif r[su.B] == FN_READ:
                n = min(de, MAX_READ, len(pending))
                mem[hl:hl + n] = list(pending[:n]); del pending[:n]
                r[su.C] = n
            r[su.F] &= ~1
        if mem[r[su.PC]] == 0x76:  # HALT: no more replies are coming
            return None, written
        sim.run()
        steps += 1
        if steps > 200000:
            raise RuntimeError("no return")
    global last_hl
    last_hl = r[su.H] * 256 + r[su.L]
    return r[su.F] & 1, written


last_hl = 0
fails = 0


def check(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


def fresh():
    mem = [0] * 65536
    mem[ORG:ORG + len(img)] = list(img)
    # the overlay: what .GOLEM reads from its own file into the work bank
    mem[sym["overlay_start"]:sym["overlay_start"] + len(img) - 0x2000] = list(img[0x2000:])
    return mem


def parse(line):
    mem = fresh()
    text = line.encode() + b"\r"
    mem[CMDLINE:CMDLINE + len(text)] = list(text)
    carry, _ = call(sym["parse_command"], mem, {su.H: CMDLINE >> 8, su.L: CMDLINE & 255})
    return carry, mem


# 1. Command line
for line, param, value in (("set volume 80", 0, 80), ("set volume 0", 0, 0), ("set volume 100", 0, 100),
                           ("set volume", 0, 0x7F), ("SET VOLUME  7 ", 0, 7), ("set volume 50:print", 0, 50),
                           ("set fx off", 1, 0), ("set fx on", 1, 1), ("Set FX On", 1, 1), ("set fx", 1, 0x7F),
                           ("set channels alt", 2, 1), ("set channels std", 2, 0), ("set channels", 2, 0x7F),
                           ("set thru on", 3, 1), ("set thru off", 3, 0), ("set  thru", 3, 0x7F),
                           ("set keys on", 4, 1), ("SET KEYS OFF", 4, 0), ("set keys", 4, 0x7F),
                           ("bank 72", 5, 72), ("BANK 0", 5, 0), ("bank 127", 5, 127), ("bank", 5, 0x7F), ("bank  79 ", 5, 79),
                           ("set loud on", 6, 1), ("SET LOUD OFF", 6, 0), ("set loud", 6, 0x7F),
                           ("patch 0", 7, 0), ("PATCH 47", 7, 47), ("patch", 7, 0x7F), ("patch  12 ", 7, 12),
                           ("channel 1 minisynth", 0x10, 3), ("channel 10 fluidsynth", 0x19, 1),
                           ("CHANNEL 16 DEFAULT", 0x1F, 0x0F), ("channel 2", 0x11, 0x7F), ("channel 3 opl3", 0x12, 2),
                           ("channel 4 mt32", 0x13, 0), ("Channel 5 OPL3:print", 0x14, 2), ("channel  12  mt32 ", 0x1B, 0),
                           ("cartridge 3", 8, 3), ("CARTRIDGE 0", 8, 0), ("cartridge 127", 8, 127), ("cartridge", 8, 0x7F),
                           ("channel 2 dx7", 0x11, 4), ("Channel 3 DX7", 0x12, 4), ("channel 4 default", 0x13, 0x0F),
                           ("channel 10 drums", 0x19, 5), ("CHANNEL 11 DRUMS", 0x1A, 5)):
    carry, mem = parse(line)
    got = (carry, mem[sym["command_mode"]], mem[sym["golem_command"]], mem[sym["golem_value"]],
           mem[sym["golem_value2"]])
    check(got == (1, CMD_SET, SET_PARAM, param, value), f"'{line.strip()}' -> SET_PARAM {param} {value:02X}")

for line in ("set volume 101", "set volume 256", "set vol 80", "set volume x", "set volume 80 1",
             "set fx maybe", "set fx o", "set fx onn", "set channels alternate", "set channels 1",
             "set thru bridge", "set key on", "set keys 1", "bank on", "bank 128", "bank 300", "set bank 72", "set bank", "banks 1", "set loud 1", "set loudness on", "set banks 1", "set", "set ", "setx volume", "set gain 1", "se volume 1",
             "patch on", "patch 128", "patches 1", "pat 1", "set patch 1",
             "channel", "channel 0 opl3", "channel 17 opl3", "channel 1 organ", "channel 1 opl33",
             "channel x opl3", "chan 1 opl3", "channel1 opl3", "channel 1 opl3 2", "channel 1 defaults",
             "channel 1 m", "engine default", "cartridge 128", "cartridge on", "cart 1", "cartridges 1",
             "set cartridge 1", "channel 1 dx", "channel 1 dx77", "channel 1 d", "channel 1 dx7 1",
             "channel 1 drum", "channel 1 drumsx", "channel 1 dr"):
    carry, _ = parse(line)
    check(carry == 0, f"'{line}' rejected")

carry, mem = parse("status")
check(carry == 1 and mem[sym["command_mode"]] == 2, "'status' still parses")
carry, mem = parse("soundfont 3")
check(carry == 1 and mem[sym["command_mode"]] == 4 and mem[sym["golem_value"]] == 3, "'soundfont 3' still parses")


# 2. Request and replies
def exchange(param, value, ready, tt=0x21):
    mem = fresh()
    mem[sym["golem_command"]] = SET_PARAM
    mem[sym["golem_value"]] = param
    mem[sym["golem_value2"]] = value
    mem[sym["golem_transaction"]] = tt
    accepted = HEADER + bytes([tt, 0x40, SET_PARAM, 0xF7])
    reply = HEADER + bytes([tt, 0x41, SET_PARAM, *ready, 0xF7])
    carry, written = call(sym["send_golem_control"], mem, replies=accepted + reply)
    return carry, written, (mem[sym["golem_status"]], mem[sym["golem_status"] + 1])


for param, value, ready in ((0, 80, (0, 80)), (1, 0, (1, 0)), (2, 1, (2, 1)), (3, 1, (3, 1)),
                            (0, 0x7F, (0, 64)), (1, 0x7F, (1, 1))):
    carry, written, status = exchange(param, value, ready)
    want = HEADER + bytes([0x21, SET_PARAM, param, value, 0xF7])
    check(written == want, f"request {param} {value:02X} is {written.hex(' ').upper()}")
    check(carry == 0 and status == ready, f"READY {ready} accepted")

carry, _, _ = exchange(0, 80, (0, 79))
check(carry is None, "READY with another value is ignored")
carry, _, _ = exchange(1, 0x7F, (2, 1))
check(carry is None, "READY for another parameter is ignored")

# soundfont still sends its 14-bit payload
mem = fresh()
mem[sym["golem_command"]] = 0x03
mem[sym["golem_value"]] = 5
mem[sym["golem_value2"]] = 0x55
mem[sym["golem_transaction"]] = 0x21
_, written = call(sym["send_golem_control"], mem, replies=HEADER + bytes([0x21, 0x41, 0x03, 5, 0, 0xF7]))
check(written == HEADER + bytes([0x21, 0x03, 5, 0, 0xF7]), f"soundfont request is {written.hex(' ').upper()}")


# 3. and 4. Printed text
def printed(entry, setup):
    mem = fresh()
    mem[0x0010] = 0xC9
    mem[0x0008] = 0xC9
    setup(mem)
    sim = Simulator(mem); sim.set_tracer(Ports())
    r = sim.registers
    r[su.SP] = 0xF000 - 2; mem[0xEFFE], mem[0xEFFF] = RET & 255, RET >> 8
    s = sym["saved_sp"]; mem[s], mem[s + 1] = 0xEFFE & 255, 0xEFFE >> 8
    r[su.PC] = entry
    text, steps = bytearray(), 0
    while r[su.PC] != RET:
        if r[su.PC] == 0x0010:
            text.append(r[su.A])
        if r[su.PC] == 0x0008:  # driver calls during cleanup: skip the M_DRVAPI byte, no carry
            sp = r[su.SP]; ret = mem[sp] + 256 * mem[sp + 1] + 1
            mem[sp], mem[sp + 1] = ret & 255, ret >> 8
            r[su.F] &= ~1
        sim.run()
        steps += 1
        if steps > 200000:
            raise RuntimeError("no return")
    return bytes(text)


def shown(param, value):
    def setup(mem):
        mem[sym["golem_value"]] = param
        mem[sym["golem_status"]] = param
        mem[sym["golem_status"] + 1] = value
    return printed(sym["command_golem_control.show_set"], setup)


for param, value, want in ((0, 80, b"volume 80"), (0, 0, b"volume 0"), (0, 100, b"volume 100"),
                           (1, 0, b"fx off"), (1, 1, b"fx on"), (2, 0, b"channels std"),
                           (2, 1, b"channels alt"), (3, 0, b"thru off"), (3, 1, b"thru on"),
                           (4, 1, b"keys on"), (4, 0, b"keys off"),
                           (5, 72, b"bank 72"), (5, 0, b"bank 0"), (6, 1, b"loud on"), (6, 0, b"loud off"),
                           (7, 5, b"patch 5"), (7, 47, b"patch 47"),
                           (0x19, 1, b"channel 10 fluidsynth"), (0x10, 0x0F, b"channel 1 default"),
                           (0x1F, 3, b"channel 16 minisynth"), (0x11, 0, b"channel 2 mt32"), (0x12, 2, b"channel 3 opl3"),
                           (8, 3, b"cartridge 3"), (8, 127, b"cartridge 127"), (0x11, 4, b"channel 2 dx7"),
                           (0x19, 5, b"channel 10 drums"), (0x12, 6, b"channel 3 -")):
    got = shown(param, value)
    check(got == b"\rGolem: " + want + b"\r", f"prints {got!r}")

mem = fresh()
text = bytes(mem[sym["msg_usage"]:sym["msg_usage"] + 160]).split(b"\0")[0]
words = (b"play", b"note", b"status", b"engine", b"rom", b"soundfont", b"bank", b"patch", b"cartridge", b"channel",
         b"output", b"usb", b"set", b"reset", b"audio")
check(all(w in text for w in words) and b".guide golem" in text, f"usage {text!r}")

# 5. save, and the shared ending of the control commands
for line, value in (("save", 0), ("SAVE", 0), ("save clear", 1), ("Save  Clear ", 1), ("save:print", 0),
                    ("save clear:print", 1)):
    carry, mem = parse(line)
    got = (carry, mem[sym["command_mode"]], mem[sym["golem_command"]], mem[sym["golem_value"]])
    check(got == (1, CMD_SAVE, SAVE, value), f"'{line.strip()}' -> SAVE {value}")
for line in ("sav", "savex", "save clea", "save clearx", "save off", "save clear 1"):
    carry, _ = parse(line)
    check(carry == 0, f"'{line}' rejected")
for line, mode, command, value in (("engine mt32", 3, 0x01, 0), ("engine fluidsynth", 3, 0x01, 1),
                                   ("engine opl3", 3, 0x01, 2), ("ENGINE OPL3", 3, 0x01, 2),
                                   ("engine minisynth", 3, 0x01, 3), ("Engine MiniSynth", 3, 0x01, 3),
                                   ("engine dx7", 3, 0x01, 4), ("ENGINE DX7", 3, 0x01, 4),
                                   ("engine drums", 3, 0x01, 5), ("Engine Drums", 3, 0x01, 5),
                                   ("engine mt32:print", 3, 0x01, 0),
                                   ("soundfont 7", 4, 0x03, 7), ("rom cm32l", 5, 0x02, 2),
                                   ("rom old", 5, 0x02, 0), ("usb bridge", 7, 0x04, 2), ("usb", 7, 0x04, 0x7F)):
    carry, mem = parse(line)
    got = (carry, mem[sym["command_mode"]], mem[sym["golem_command"]], mem[sym["golem_value"]])
    check(got == (1, mode, command, value), f"'{line}' still -> mode {mode} command {command:02X} {value:02X}")
for line in ("engine mt32 x", "soundfont 7 7", "rom new old", "engine", "engine opl", "engine opl33", "engine o",
             "engine mini", "engine minisynthx", "engine m", "engine mi", "engine dx", "engine d", "engine dx70",
             "engine defaul", "engine drum", "engine drumsx", "engine dr"):
    carry, _ = parse(line)
    check(carry == 0, f"'{line}' rejected")

# 6. Status names the OPL3 engine
def status_text(engine, availability):
    # The audio query that ends it (SET_PARAM 9 7F, transaction 1): an old
    # firmware's "invalid parameter", so no audio line
    mem = fresh()
    g = sym["golem_status"]
    mem[g:g + 7] = [0x7F, 0, availability, engine, 0x7F, 0x7F, 0x7F]
    s = sym["saved_sp"]; mem[s], mem[s + 1] = 0xEFFE & 255, 0xEFFE >> 8
    call(sym["print_golem_status"], mem, replies=HEADER + bytes([0x01, 0x42, SET_PARAM, 0x04, 0xF7]))
    return bytes(call_printed)


# With OPL3 active, a second exchange asks for the bank (SET_PARAM 5 7F)
mem = fresh()
g = sym["golem_status"]
mem[g:g + 7] = [0x7F, 0, 4, 2, 0x7F, 0x7F, 0x7F]
mem[sym["golem_transaction"]] = 0x10
s_ = sym["saved_sp"]; mem[s_], mem[s_ + 1] = 0xEFFE & 255, 0xEFFE >> 8
carry, written = call(sym["print_golem_status"], mem,
                      replies=HEADER + bytes([0x11, 0x40, SET_PARAM, 0xF7])
                      + HEADER + bytes([0x11, 0x41, SET_PARAM, 5, 72, 0xF7]))
text = bytes(call_printed)
check(written.startswith(HEADER + bytes([0x11, SET_PARAM, 5, 0x7F, 0xF7])), f"bank query {written.hex(' ').upper()}")
check(text.startswith(b"\rGolem: engine OPL3; bank 72; no MT32 ROM"), f"status with the bank: {text!r}")
got = status_text(0x7F, 0)
check(got.startswith(b"\rGolem: engine none;"), f"status with no engine: {got!r}")

# With MiniSynth active, the same for its patch (SET_PARAM 7 7F)
mem = fresh()
mem[g:g + 7] = [0x7F, 0, 8, 3, 0x7F, 0x7F, 0x7F]
mem[sym["golem_transaction"]] = 0x10
mem[s_], mem[s_ + 1] = 0xEFFE & 255, 0xEFFE >> 8
carry, written = call(sym["print_golem_status"], mem,
                      replies=HEADER + bytes([0x11, 0x40, SET_PARAM, 0xF7])
                      + HEADER + bytes([0x11, 0x41, SET_PARAM, 7, 5, 0xF7]))
text = bytes(call_printed)
check(written.startswith(HEADER + bytes([0x11, SET_PARAM, 7, 0x7F, 0xF7])), f"patch query {written.hex(' ').upper()}")
check(text.startswith(b"\rGolem: engine MiniSynth; patch 5; no MT32 ROM"), f"status with the patch: {text!r}")

# With DX7 active, its cartridge (SET_PARAM 8 7F) then its patch (SET_PARAM 7 7F)
mem = fresh()
mem[g:g + 7] = [0x7F, 0, 16, 4, 0x7F, 0x7F, 0x7F]
mem[sym["golem_transaction"]] = 0x10
mem[s_], mem[s_ + 1] = 0xEFFE & 255, 0xEFFE >> 8
carry, written = call(sym["print_golem_status"], mem,
                      replies=[HEADER + bytes([0x11, 0x40, SET_PARAM, 0xF7])
                               + HEADER + bytes([0x11, 0x41, SET_PARAM, 8, 2, 0xF7]),
                               HEADER + bytes([0x12, 0x40, SET_PARAM, 0xF7])
                               + HEADER + bytes([0x12, 0x41, SET_PARAM, 7, 37, 0xF7])])
text = bytes(call_printed)
check(written.startswith(HEADER + bytes([0x11, SET_PARAM, 8, 0x7F, 0xF7]) + HEADER + bytes([0x12, SET_PARAM, 7, 0x7F, 0xF7])),
      f"cartridge and patch queries {written.hex(' ').upper()}")
check(text.startswith(b"\rGolem: engine DX7; cartridge 2; patch 37; no MT32 ROM"), f"status with DX7: {text!r}")

# No cartridge on the card: the first query fails (05), only the patch
mem = fresh()
mem[g:g + 7] = [0x7F, 0, 16, 4, 0x7F, 0x7F, 0x7F]
mem[sym["golem_transaction"]] = 0x10
mem[s_], mem[s_ + 1] = 0xEFFE & 255, 0xEFFE >> 8
carry, written = call(sym["print_golem_status"], mem,
                      replies=[HEADER + bytes([0x11, 0x42, SET_PARAM, 0x05, 0xF7]),
                               HEADER + bytes([0x12, 0x40, SET_PARAM, 0xF7])
                               + HEADER + bytes([0x12, 0x41, SET_PARAM, 7, 0, 0xF7])])
text = bytes(call_printed)
check(text.startswith(b"\rGolem: engine DX7; patch 0; no MT32 ROM"), f"status with DX7, no cartridge: {text!r}")

# With the drums active, the kit (SET_PARAM 7 7F)
mem = fresh()
mem[g:g + 7] = [0x7F, 0, 32, 5, 0x7F, 0x7F, 0x7F]
mem[sym["golem_transaction"]] = 0x10
mem[s_], mem[s_ + 1] = 0xEFFE & 255, 0xEFFE >> 8
carry, written = call(sym["print_golem_status"], mem,
                      replies=[HEADER + bytes([0x11, 0x40, SET_PARAM, 0xF7])
                               + HEADER + bytes([0x11, 0x41, SET_PARAM, 7, 2, 0xF7])])
text = bytes(call_printed)
check(written.startswith(HEADER + bytes([0x11, SET_PARAM, 7, 0x7F, 0xF7])), f"kit query {written.hex(' ').upper()}")
check(text.startswith(b"\rGolem: engine Drums; kit 2; no MT32 ROM"), f"status with the drums: {text!r}")

# The second line: where the Pi sends its audio (SET_PARAM 9 7F)
def status_audio(value, reply=None):
    mem = fresh()
    mem[g:g + 7] = [0x7F, 0, 2, 1, 0x7F, 0, 0]          # FluidSynth, SoundFont 0
    mem[sym["golem_transaction"]] = 0x20
    mem[s_], mem[s_ + 1] = 0xEFFE & 255, 0xEFFE >> 8
    carry, written = call(sym["print_golem_status"], mem,
                          replies=reply or [HEADER + bytes([0x21, 0x40, SET_PARAM, 0xF7])
                                            + HEADER + bytes([0x21, 0x41, SET_PARAM, 9, value, 0xF7]),
                                            HEADER + bytes([0x22, 0x42, SET_PARAM, 0x04, 0xF7])])   # no CPU readings
    return carry, written, bytes(call_printed), mem


carry, written, text, mem = status_audio(2)
check(written == HEADER + bytes([0x21, SET_PARAM, 9, 0x7F, 0xF7]) + HEADER + bytes([0x22, SET_PARAM, 0x0A, 0x7F, 0xF7]),
      f"audio query, then the CPU one {written.hex(' ').upper()}")
check(text.endswith(b"; SoundFont 0\rGolem: audio to Next (I2S)") and carry == 0, f"status, I2S: {text!r}")
for value, want in ((0, b"audio to Pi jack (PWM)"), (1, b"audio to Pi HDMI"),
                    (4, b"audio to Pi jack (PWM); Next sound in"), (5, b"audio to Pi HDMI; Next sound in"),
                    (3, b"audio to -")):
    _, _, text, _ = status_audio(value)
    check(text.endswith(b"\rGolem: " + want), f"status, audio {value}: {text!r}")
_, _, text, _ = status_audio(0, reply=HEADER + bytes([0x21, 0x42, SET_PARAM, 0x04, 0xF7]))
check(text.endswith(b"; SoundFont 0"), f"older firmware: no audio line {text!r}")

# The CPU line: SET_PARAM 0A-0E, one query each (transactions 22-26)
readings = ((0x0A, 60), (0x0B, 23), (0x0C, 61), (0x0D, 52), (0x0E, 0))
cpu_replies = [HEADER + bytes([0x21, 0x40, SET_PARAM, 0xF7]) + HEADER + bytes([0x21, 0x41, SET_PARAM, 9, 2, 0xF7])]
for t, (param, value) in enumerate(readings, 0x22):
    cpu_replies.append(HEADER + bytes([t, 0x40, SET_PARAM, 0xF7]) + HEADER + bytes([t, 0x41, SET_PARAM, param, value, 0xF7]))
carry, written, text, mem = status_audio(2, reply=cpu_replies)
check(text.endswith(b"\rGolem: audio to Next (I2S)\rGolem: CPU 1500 MHz; load 23% (peak 61%); 52 C; gaps 0")
      and carry == 0 and last_hl == sym["msg_crlf"], f"status, CPU line: {text!r}")
check(all(bytes([SET_PARAM, p, 0x7F]) in written for p, _ in readings),
      "status queries 0A-0E")

# 6b. .golem audio [next|jack|hdmi]: SET_PARAM 9, query first, set only a new route
CMD_AUDIO = 11
for line, choice in (("audio", 0x7F), ("audio next", 2), ("AUDIO JACK", 4), ("audio hdmi", 5),
                     ("Audio  Hdmi ", 5), ("audio next:print", 2)):
    carry, mem = parse(line)
    got = (carry, mem[sym["command_mode"]], mem[sym["audio_choice"]])
    check(got == (1, CMD_AUDIO, choice), f"'{line.strip()}' -> audio {choice:02X}: {got}")
for line in ("audio x", "audio nex", "audio hdmi 1", "audi next", "audio jacks", "audioo", "audio i2s", "audio pwm"):
    carry, _ = parse(line)
    check(carry == 0, f"'{line}' rejected")


def audio(choice, current, set_reply=None, query_reply=None):
    mem = fresh()
    mem[sym["audio_choice"]] = choice
    mem[sym["golem_transaction"]] = 0x20
    q = query_reply or HEADER + bytes([0x21, 0x40, SET_PARAM, 0xF7]) + HEADER + bytes([0x21, 0x41, SET_PARAM, 9, current, 0xF7])
    s = set_reply or HEADER + bytes([0x22, 0x40, SET_PARAM, 0xF7]) + HEADER + bytes([0x22, 0x41, SET_PARAM, 9, choice, 0xF7])
    carry, written = call(sym["golem_audio"], mem, replies=[q, s])
    return carry, written, bytes(call_printed)


QUERY9 = HEADER + bytes([0x21, SET_PARAM, 9, 0x7F, 0xF7])
carry, written, text = audio(0x7F, 2)
check(carry == 0 and written == QUERY9 and text == b"\rGolem: audio to Next (I2S)" and last_hl == sym["msg_crlf"],
      f"audio: reports only {written.hex(' ').upper()} {text!r}")
carry, written, text = audio(2, 2)
check(carry == 0 and written == QUERY9 and last_hl == sym["msg_crlf"], f"audio next with next in use: nothing set {written.hex(' ').upper()}")
for choice, current, want in ((5, 2, b"audio to Pi HDMI; Next sound in"), (4, 2, b"audio to Pi jack (PWM); Next sound in"),
                              (2, 5, b"audio to Next (I2S)")):
    carry, written, text = audio(choice, current)
    check(carry == 0 and written == QUERY9 + HEADER + bytes([0x22, SET_PARAM, 9, choice, 0xF7]),
          f"audio {choice:02X} from {current:02X}: query, then set {written.hex(' ').upper()}")
    check(text == b"\rGolem: " + want and last_hl == sym["msg_audio_restart"], f"audio {choice:02X}: {text!r}, restart message")
carry, written, text = audio(5, 2, set_reply=HEADER + bytes([0x22, 0x40, SET_PARAM, 0xF7]) + HEADER + bytes([0x22, 0x42, SET_PARAM, 0x06, 0xF7]))
check(carry == 1 and text == b"", f"audio: the Pi cannot save it: carry, nothing printed {text!r}")
carry, written, text = audio(5, 2, query_reply=HEADER + bytes([0x21, 0x42, SET_PARAM, 0x04, 0xF7]))
check(carry == 1 and written == QUERY9 and text == b"", "audio: older firmware refuses the query: carry, nothing set")
mem = fresh()
text = bytes(mem[sym["msg_audio_restart"]:sym["msg_audio_restart"] + 40]).split(b"\0")[0]
check(text == b"\x01the Pi restarts: wait for it\r", f"restart message {text!r}")

# 7. play FILE BANK
for line, name, bank in (("play song.mid", b"song.mid", 0xFF), ("play song.mid 58", b"song.mid", 58),
                         ('play "my song.mid" 0', b"my song.mid", 0), ('PLAY "c:/m/x.mid"  127 ', b"c:/m/x.mid", 127),
                         ("play song.mid 72:print", b"song.mid", 72)):
    carry, mem = parse(line)
    got = bytes(mem[sym["filename"]:sym["filename"] + len(name) + 1])
    check(carry == 1 and mem[sym["command_mode"]] == 0 and got == name + b"\0" and mem[sym["play_bank"]] == bank,
          f"'{line.strip()}' -> play {name.decode()} bank {bank:02X}")
for line in ("play song.mid 128", "play song.mid x", "play song.mid 5 6", "play song.mid -1", "play song.mid 300"):
    carry, _ = parse(line)
    check(carry == 0, f"'{line}' rejected")

for bank, want in ((58, True), (0xFF, False)):
    mem = fresh()
    mem[sym["driver_caps"]] = 0x02          # RX
    mem[sym["driver_caps"] + 1] = 0         # output: the Golem
    mem[sym["play_bank"]] = bank
    carry, written = call(sym["select_engine"], mem)
    if want:
        check(written[:6] == HEADER and written[7:] == bytes([SET_PARAM, 5, 58, 0xF7]),
              f"select_engine sends the bank first: {written.hex(' ').upper()}")
    else:
        check(carry == 0 and written == b"", "without a bank select_engine sends nothing (.golem)")

# .golem note without a channel: 2 with the MT-32 (it does not play 1), else 1
_, mem = parse("note 60 100 2")
check(mem[sym["note_channel"]] == 0xFF, "note without a channel: decided later")
for engine, want in ((0, 1), (1, 0), (2, 0)):
    mem = fresh()
    mem[sym["driver_caps"]] = 0x02
    mem[sym["driver_caps"] + 1] = 0
    mem[sym["note_channel"]] = 0xFF
    status = bytes([0x7F, 0, 0x07, engine, 0x7F, 0x7F, 0x7F])
    start = list(mem)
    _, asked = call(sym["note_default_channel"], mem)   # the simulator is repeatable:
    mem[:] = start                                     # the same transaction again
    t = asked[6]
    carry, written = call(sym["note_default_channel"], mem,
                          replies=HEADER + bytes([t, 0x40, 0x00, 0xF7])
                                  + HEADER + bytes([t, 0x43, 0x00]) + status + b"\xf7")
    check(written[6:] and written[7] == 0x00 and mem[sym["note_channel"]] == want,
          f"active engine {engine}: channel {mem[sym['note_channel']] + 1} (GET_STATUS asked)")
mem = fresh()
mem[sym["driver_caps"]] = 0x02
mem[sym["note_channel"]] = 4
carry, written = call(sym["note_default_channel"], mem)
check(written == b"" and mem[sym["note_channel"]] == 4, "a channel given: kept, nothing asked")
mem = fresh()
mem[sym["driver_caps"]] = 0x02
mem[sym["note_channel"]] = 0xFF
carry, written = call(sym["note_default_channel"], mem)
check(mem[sym["note_channel"]] == 0, f"waiting for the answer: already channel 1 ({mem[sym['note_channel']]})")

# 8. load_overlay: the rest of the dot's file (after its first 8K) into the
# work bank, through M_GETHANDLE and F_READ
M_GETHANDLE, F_READ = 0x8D, 0x9D


def run_loader(file_rest, handle_ok=True):
    """Runs load_overlay; rst $08 serves M_GETHANDLE and F_READ from file_rest."""
    mem = [0] * 65536
    mem[ORG:ORG + 0x2000] = list(img[:0x2000])  # only the first 8K is loaded
    mem[0x0008] = 0xC9
    sim = Simulator(mem); sim.set_tracer(Ports())
    r = sim.registers
    r[su.SP] = 0xF000 - 2; mem[0xEFFE], mem[0xEFFF] = RET & 255, RET >> 8
    r[su.PC] = sym["load_overlay"]
    rest, calls, steps = bytearray(file_rest), [], 0
    while r[su.PC] != RET:
        if r[su.PC] == 0x0008:
            sp = r[su.SP]; ret = mem[sp] + 256 * mem[sp + 1]
            call_no = mem[ret]; calls.append(call_no)
            ret += 1
            mem[sp], mem[sp + 1] = ret & 255, ret >> 8
            if call_no == M_GETHANDLE:
                r[su.A] = 7
                r[su.F] = (r[su.F] & ~1) | (0 if handle_ok else 1)
            elif call_no == F_READ:
                hl = r[su.H] * 256 + r[su.L]; bc = r[su.B] * 256 + r[su.C]
                n = min(bc, len(rest)) if r[su.A] == 7 else 0
                mem[hl:hl + n] = list(rest[:n]); del rest[:n]
                r[su.B], r[su.C] = n >> 8, n & 255
                r[su.F] &= ~1
        sim.run()
        steps += 1
        if steps > 200000:
            raise RuntimeError("no return")
    return r[su.F] & 1, mem, calls


overlay = img[0x2000:]
size = sym["overlay_size"]
check(len(img) == 0x2000 + size and size > 0, f"the file: 8K, then the overlay ({size} bytes)")
check(sym["base_end"] <= ORG + 0x2000, f"the first part ends at ${sym['base_end']:04X}, inside 8K")
carry, mem, calls = run_loader(overlay)
o = sym["overlay_start"]
check(carry == 0 and calls == [M_GETHANDLE, F_READ] and bytes(mem[o:o + size]) == overlay,
      "load_overlay reads the whole overlay to its address")
carry, _, _ = run_loader(overlay[:-1])
check(carry == 1, "a file one byte short: carry (error_overlay)")
carry, _, calls = run_loader(overlay, handle_ok=False)
check(carry == 1 and calls == [M_GETHANDLE], "no handle: carry, nothing read")
sys.exit(1 if fails else 0)
