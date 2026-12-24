"""Builds tests/zxbasic/gseq_interactive_test.bas with ZX Basic and runs it in a
Z80 simulator with the GSEQ library bank, to check the phase 2 calls of the
ZX Basic binding (GsArm, GsFade, GsLayer, GsQuery's 14-byte block).

The model maps 8K banks in slots 2-7 on NextReg $52-$57 writes (saving the
slot's RAM back to its bank first, as the library keeps its state in its own
bank), serves GOLEM.DRV's ACQUIRE and WRITE, and gives a millisecond clock on
ports $0B0B/$0C0B from the CPU's T-states at 3.5 MHz.

    python3 tools/ci/test_gseq_binding.py --sjasmplus /tmp/sjasmplus/sjasmplus --zxbc /tmp/zxbasic/zxbc.py --skoolkit /tmp/skoolkit
"""
import argparse, re, shutil, struct, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--sjasmplus", default="sjasmplus")
ap.add_argument("--zxbc", default="zxbc.py")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
args = ap.parse_args()
sys.path.insert(0, args.skoolkit)
sys.path.insert(0, str(args.repo / "tools" / "host"))
from skoolkit.simulator import Simulator
from skoolkit import simutils as su
sys.path.insert(0, str(Path(__file__).resolve().parent))
import z80n  # noqa: E402
import gseq

with tempfile.TemporaryDirectory() as t:
    t = Path(t)
    shutil.copytree(args.repo / "src", t / "src"); shutil.copytree(args.repo / "include", t / "include")
    shutil.copytree(args.repo / "tests" / "zxbasic", t / "tests" / "zxbasic")
    for f in (t / "src").rglob("*.s"):
        f.write_text(re.sub(r"(?m)^(\s*)opt zxnext", r"\1; opt zxnext", f.read_text()))
    subprocess.run([args.sjasmplus, "--zxnext", "--nologo", "--msg=war", "--raw=lib.bin", "gseq_e000.s"],
                   cwd=t / "src" / "lib", check=True, capture_output=True)
    library = (t / "src" / "lib" / "lib.bin").read_bytes()
    subprocess.run([sys.executable, args.zxbc, "gseq_interactive_test.bas", "-o", "prog.bin"],
                   cwd=t / "tests" / "zxbasic", check=True, capture_output=True)
    program = (t / "tests" / "zxbasic" / "prog.bin").read_bytes()


def vlq(value):
    return gseq.encode_vlq(value)


def marker(text):
    body = text.encode()
    return b"\xFF\x06" + vlq(len(body)) + body


END = vlq(0) + b"\xFF\x2F\x00"
SONG = (b"MThd" + struct.pack(">IHHH", 6, 0, 1, 96) + b"MTrk")
TRACK = (vlq(0) + marker("label:explore")
         + vlq(0) + b"\x91\x3C\x64" + vlq(48) + b"\x91\x40\x64" + vlq(144) + b"\x81\x40\x00"
         + vlq(0) + marker("jump:1:fight") + vlq(0) + marker("jump:0:explore")
         + vlq(0) + marker("label:fight")
         + vlq(0) + b"\xB2\x07\x64" + vlq(0) + b"\x92\x43\x64" + vlq(48) + b"\x81\x3C\x00"
         + vlq(0) + marker("mark:5") + vlq(144) + b"\x82\x43\x00"
         + vlq(0) + marker("jump:0:fight") + END)
GSQ = gseq.convert(SONG + struct.pack(">I", len(TRACK)) + TRACK, False)[0]


class Machine:
    def __init__(self):
        self.mem = [0] * 65536
        self.mem[0x0008] = self.mem[0x0010] = 0xC9
        self.store = {40: list(library) + [0] * (8192 - len(library))}
        for i in range(-(-len(GSQ) // 8192)):
            chunk = list(GSQ[i * 8192:(i + 1) * 8192])
            self.store[41 + i] = chunk + [0] * (8192 - len(chunk))
        self.slots = {s: 100 + s for s in range(2, 8)}   # RAM banks of their own
        for s, b in self.slots.items():
            self.store[b] = [0] * 8192
        self.mem[0x8000:0x8000 + len(program)] = list(program)
        self.store[104][:len(program)] = list(program)
        self.mem[23296] = -(-len(GSQ) // 8192)
        self.select = 0
        self.writes, self.printed = [], []
        self.sim = z80n.enable(Simulator(self.mem))
        self.sim.set_tracer(self)

    def ms(self):
        return self.sim.registers[su.T] // 3500

    def read_port(self, regs, port):
        if port == 0x0B0B: return self.ms() & 255
        if port == 0x0C0B: return self.ms() >> 8 & 255
        if port == 0x243B: return self.select
        if port == 0x253B:
            if 0x52 <= self.select <= 0x57: return self.slots[self.select - 0x50]
            if self.select in (0x50, 0x51): return 0xFF
            return 0
        return 0xFF

    def write_port(self, regs, port, value, t=0):
        if port == 0x243B:
            self.select = value
        elif port == 0x253B and 0x52 <= self.select <= 0x57:
            slot = self.select - 0x50
            if self.slots[slot] != value:
                base = slot * 0x2000
                self.store[self.slots[slot]] = self.mem[base:base + 0x2000]
                self.mem[base:base + 0x2000] = self.store.setdefault(value, [0] * 8192)
                self.slots[slot] = value

    def run(self):
        r = self.sim.registers
        r[su.SP] = 0x7F00
        self.mem[0x7F00], self.mem[0x7F01] = 0x00, 0x70
        r[su.PC] = 0x8000
        while r[su.PC] != 0x7000:
            pc = r[su.PC]
            if pc == 0x10:
                self.printed.append(r[su.A])
            elif pc == 0x08:
                sp = r[su.SP]; ret = self.mem[sp] + 256 * self.mem[sp + 1] + 1
                self.mem[sp], self.mem[sp + 1] = ret & 255, ret >> 8
                assert self.slots.get(0, 0xFF) == 0xFF
                if r[su.B] == 2:
                    hl, n = r[su.H] * 256 + r[su.L], r[su.D] * 256 + r[su.E]
                    self.writes.append((self.ms(), bytes(self.mem[hl:hl + n])))
                    r[su.B], r[su.C] = 0, n
                r[su.F] &= ~1
            self.sim.run()
            if self.ms() > 4000:
                raise RuntimeError("the program does not end")


m = Machine()
m.run()
stream = b"".join(d for _, d in m.writes)
times = []
for ms, data in m.writes:
    times += [ms] * len(data)
messages, i = [], 0
while i < len(stream):
    status = stream[i]
    size = 1 + gseq.channel_data_length(status) if 0x80 <= status < 0xF0 else 1
    messages.append((times[i], stream[i:i + size].hex(" ")))
    i += size
messages = messages[64:]                     # after the start cleanup
start = messages[0][0]
messages = [(ms - start, msg) for ms, msg in messages]
fails = 0


def check(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


printed = bytes(m.printed).decode("latin1").split()
check(len(printed) == 14, f"GsQuery block printed: {printed}")
fight = [ms for ms, msg in messages if msg == "92 43 64"]
check(fight and abs(fight[0] - 1000) <= 10, f"GsArm(GS_HOOK_JUMP,1): fight at 1000 ms: {fight[:3]}")
cc7 = [int(msg[-2:], 16) for ms, msg in messages if msg.startswith("b2 07")]
check(len(cc7) > 5 and cc7[-1] == 0 and cc7[1:] == sorted(cc7[1:], reverse=True), f"GsFade: CC7 falls to 0: {cc7}")
check(any(msg == "b2 7b 00" for _, msg in messages), "silenced at 0")
silent = [ms for ms, msg in messages if msg == "92 43 64" and 1500 < ms + start < 1700]
check(not silent, "no Note On while silenced")
back = [ms for ms, msg in messages if msg == "92 43 64" and ms + start > 1700]
check(back, f"GsLayer(3,1) brings it back: {back[:2]}")
if len(printed) == 14:
    check(printed[10] == "005" and int(printed[11]) >= 1, f"mark 5 in gsInfo(10), count {printed[11]}")
sys.exit(1 if fails else 0)
