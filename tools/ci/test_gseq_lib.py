"""Runs the GSEQ library (src/lib/gseq.s) in a Z80 simulator against files
made by tools/host/gseq.py, for phase 1 playback and the phase 2
interactive records (docs/m6-interactive.md).

The harness models what the library touches: the MMU slot of the data window
(NextReg writes map 8K banks of the file there), GOLEM.DRV's WRITE (every byte
taken, stamped with the client's clock) and the client's millisecond clock.
Each scenario pumps every few ms and checks the MIDI messages that come out
and when.

    python3 tools/ci/test_gseq_lib.py --sjasmplus /tmp/sjasmplus/sjasmplus --skoolkit /tmp/skoolkit
"""
from __future__ import annotations

import argparse, re, struct, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--sjasmplus", default="sjasmplus")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
ap.add_argument("-k", help="only scenarios whose name contains this")
args = ap.parse_args()
sys.path.insert(0, args.skoolkit)
sys.path.insert(0, str(args.repo / "tools" / "host"))
from skoolkit.simulator import Simulator
from skoolkit import simutils as su
sys.path.insert(0, str(Path(__file__).resolve().parent))
import z80n  # noqa: E402
import gseq

RET = 0x7000
OUT = 0x6000          # 16-byte output buffer
KEYS = 0x6800         # 2048-byte key table
BANKS = 0x6100        # bank table
WINDOW_REG, WINDOW = 0x56, 0xC000
FIRST_BANK = 20

with tempfile.TemporaryDirectory() as t:
    t = Path(t)
    (t / "test.s").write_text(
        f'        org $8000\n        include "{args.repo}/include/mt32_api.inc"\n'
        f'        include "{args.repo}/src/lib/gseq.s"\n')
    subprocess.run([args.sjasmplus, "--zxnext", "--nologo", "--msg=war", "--raw=o.bin", "--sym=o.sym", "test.s"],
                   cwd=t, check=True, capture_output=True)
    IMG = (t / "o.bin").read_bytes()
    SYM = {}
    for line in (t / "o.sym").read_text().splitlines():
        m = re.match(r"(\S+):\s+EQU\s+0x([0-9A-F]+)", line)
        if m:
            SYM[m.group(1).lower()] = int(m.group(2), 16)


class Next:
    """Memory, banks, NextReg and the driver, for one run of the library."""

    def __init__(self, gsq: bytes):
        self.mem = [0] * 65536
        self.mem[0x8000:0x8000 + len(IMG)] = list(IMG)
        self.mem[0x0008] = 0xC9
        self.banks = {FIRST_BANK + i: list(gsq[i * 8192:(i + 1) * 8192]) for i in range(-(-len(gsq) // 8192))}
        table = [len(self.banks)] + sorted(self.banks)
        self.mem[BANKS:BANKS + len(table)] = table
        self.select = 0
        self.now = 0
        self.out = []          # (ms, bytes) of each WRITE
        self.sim = z80n.enable(Simulator(self.mem))
        self.sim.set_tracer(self)

    # NextReg: a write to the window register maps a bank (or the caller's 0)
    def read_port(self, regs, port):
        if port == 0x243B:
            return self.select
        if port == 0x253B:
            return 0
        return 0xFF

    def write_port(self, regs, port, value, t=0):
        if port == 0x243B:
            self.select = value
        elif port == 0x253B and self.select == WINDOW_REG:
            bank = self.banks.get(value, [])
            self.mem[WINDOW:WINDOW + 8192] = bank + [0] * (8192 - len(bank))

    def call(self, name, a=0, b=0, c=0, de=0, hl=0):
        r = self.sim.registers
        r[su.A], r[su.B], r[su.C] = a, b, c
        r[su.D], r[su.E], r[su.H], r[su.L] = de >> 8, de & 255, hl >> 8, hl & 255
        r[su.SP] = 0xF000 - 2
        self.mem[0xEFFE], self.mem[0xEFFF] = RET & 255, RET >> 8
        r[su.PC] = SYM[name]
        steps = 0
        while r[su.PC] != RET:
            if r[su.PC] == 0x0008:
                sp = r[su.SP]
                ret = self.mem[sp] + 256 * self.mem[sp + 1] + 1
                self.mem[sp], self.mem[sp + 1] = ret & 255, ret >> 8
                assert r[su.B] == 2, "only WRITE is expected"
                hl, n = r[su.H] * 256 + r[su.L], r[su.D] * 256 + r[su.E]
                self.out.append((self.now, bytes(self.mem[hl:hl + n])))
                r[su.B], r[su.C] = 0, n
                r[su.F] &= ~1
            self.sim.run()
            steps += 1
            if steps > 2_000_000:
                raise RuntimeError(f"{name} does not return")
        return r[su.A], bool(r[su.F] & 1)

    def open(self):
        self.call("gs_init", a=WINDOW_REG, de=KEYS, hl=OUT)
        a, carry = self.call("gs_open", hl=BANKS, de=0)
        assert not carry, f"gs_open failed: {a}"
        self.call("gs_start", de=0)

    def run_until(self, ms, step=5, actions=None):
        """Pump every `step` ms up to `ms`; actions: {ms: callable(next)}."""
        actions = dict(actions or {})
        while self.now <= ms:
            for at in sorted(a for a in actions if a <= self.now):
                actions.pop(at)(self)
            self.call("gs_pump", de=self.now & 0xFFFF, b=4)
            self.now += step

    def messages(self):
        """(ms, message) for each MIDI message written, split from the stream."""
        result, pending, when = [], b"", 0
        for ms, data in self.out:
            for byte in data:
                if byte & 0x80 and byte != 0xF7 and pending and pending[0] != 0xF0:
                    pending = b""
                if byte & 0x80 and byte not in (0xF7,):
                    if not pending or pending[0] != 0xF0 or byte == 0xF0:
                        pending, when = bytes([byte]), ms
                        if byte >= 0xF8:
                            result.append((ms, pending)); pending = b""
                        continue
                pending += bytes([byte])
                if pending[0] == 0xF0:
                    if byte == 0xF7:
                        result.append((when, pending)); pending = b""
                elif len(pending) == 1 + gseq.channel_data_length(pending[0]):
                    result.append((when, pending)); pending = b""
        return result

    def music(self, after=0):
        """Messages after the start cleanup (CC64/123/120/7 on 16 channels), with
        times in song time: the song clock starts when the cleanup has left."""
        msgs = self.messages()[16 * 4:]
        start = msgs[0][0] if msgs else 0   # every song here starts at 0 ms
        self.shift = start                  # harness ms = song ms + shift
        return [(ms - start, m) for ms, m in msgs if ms - start >= after]


def vlq(value):
    return gseq.encode_vlq(value)


def marker(value):
    body = value.encode()
    return b"\xFF\x06" + vlq(len(body)) + body


def smf(track, division=96):
    return (b"MThd" + struct.pack(">IHHH", 6, 0, 1, division)
            + b"MTrk" + struct.pack(">I", len(track)) + track)


END = vlq(0) + b"\xFF\x2F\x00"
fails = 0


def check(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


def near(got, want, tolerance=6):
    return abs(got - want) <= tolerance


def scenario(name):
    def wrap(function):
        if not args.k or args.k in name:
            print(f"-- {name}")
            function()
        return function
    return wrap


# ---------------------------------------------------------------- phase 1

@scenario("linear playback matches the converter")
def _():
    track = (vlq(0) + b"\xC1\x05" + vlq(0) + b"\x91\x3C\x64" + vlq(48) + b"\xB1\x07\x50"
             + vlq(48) + b"\x81\x3C\x00" + vlq(0) + b"\xF0\x05\x41\x10\x16\x12\xF7" + END)
    out, _ = gseq.convert(smf(track), False)
    decoded = gseq.decode(out)
    n = Next(out); n.open(); n.run_until(800)
    got = n.music()
    want = [(ms, p) for ms, kind, p in decoded.records if kind == "midi"]
    check([m for _, m in got] == [m for _, m in want], f"same messages ({len(got)})")
    check(all(near(g, w) for (g, _), (w, _) in zip(got, want)), f"on time: {[g for g, _ in got]} vs {[w for w, _ in want]}")


# ---------------------------------------------------------------- phase 2

def song():
    """explore 0-1000 ms, jump:1:fight and jump:0:explore at 1000; fight 1000-2000,
    jump:0:fight at 2000. A note on channel 2 is held across the jump point."""
    return smf(
        vlq(0) + marker("label:explore")
        + vlq(0) + b"\x91\x3C\x64"
        + vlq(48) + b"\x91\x40\x64"
        + vlq(144) + b"\x81\x40\x00"
        + vlq(0) + marker("jump:1:fight")
        + vlq(0) + marker("jump:0:explore")
        + vlq(0) + marker("label:fight")
        + vlq(0) + b"\x92\x43\x64"
        + vlq(48) + b"\x81\x3C\x00"
        + vlq(0) + marker("mark:5")
        + vlq(144) + b"\x82\x43\x00"
        + vlq(0) + marker("jump:0:fight")
        + END)


def notes(msgs):
    return [(ms, m.hex(" ")) for ms, m in msgs if m[0] & 0xE0 == 0x80]


@scenario("hook 0 loops; held note released from the precalculated Note Off")
def _():
    n = Next(gseq.convert(song(), False)[0]); n.open(); n.run_until(1600)
    got = notes(n.music())
    # 1000 ms: 81 40 ends; hook 1 not armed; hook 0 jumps back to explore:
    # 91 3C 64 again at ~1000, and the old 3C is released at 1250 (pending).
    starts = [ms for ms, m in got if m == "91 3c 64"]
    check(len(starts) == 2 and near(starts[1], 1000), f"explore again at 1000 ms: {starts}")
    offs = [ms for ms, m in got if m == "81 3c 00"]
    check(any(near(ms, 1250) for ms in offs), f"held note released at 1250 ms: {offs}")
    check(not any(m == "92 43 64" for _, m in got), "fight never played")


@scenario("a jump releases only the sustain pedals that are down")
def _():
    # Every channel the song uses got CC64=0 at each jump (3 bytes each): with
    # many channels the jump was late on the cable (1.4.0 test session)
    n = Next(gseq.convert(song(), False)[0]); n.open(); n.run_until(1600)
    pedal = [(ms, m.hex(" ")) for ms, m in n.music() if m[0] & 0xF0 == 0xB0 and m[1] == 64]
    check(not pedal, f"no pedal used: none released at the jump: {pedal}")

    with_pedal = smf(
        vlq(0) + marker("label:explore")
        + vlq(0) + b"\xB1\x40\x7F"                # pedal down on channel 2
        + vlq(0) + b"\x91\x3C\x64"
        + vlq(48) + b"\x81\x3C\x00"
        + vlq(144) + marker("jump:0:explore")
        + vlq(0) + b"\x92\x43\x64"
        + END)
    n = Next(gseq.convert(with_pedal, False)[0]); n.open(); n.run_until(1100)
    pedal = [(ms, m.hex(" ")) for ms, m in n.music() if m[0] & 0xF0 == 0xB0 and m[1] == 64]
    released = [ms for ms, m in pedal if m == "b1 40 00"]
    check(released and near(released[0], 1000) and all(m in ("b1 40 7f", "b1 40 00") for _, m in pedal),
          f"pedal down on channel 2: released at the jump, only there: {pedal}")

    def send_pedal(n):
        n.mem[0xC000:0xC003] = [0xB2, 0x40, 0x7F]   # the game's own pedal, channel 3
        n.call("gs_send", hl=0xC000, b=3)
    n = Next(gseq.convert(song(), False)[0]); n.open()
    n.run_until(1600, actions={100: send_pedal})
    pedal = [(ms, m.hex(" ")) for ms, m in n.music() if m[0] & 0xF0 == 0xB0 and m[1] == 64]
    check([m for _, m in pedal] == ["b2 40 7f", "b2 40 00"] and near(pedal[1][0], 1000),
          f"a pedal the game sent with gs_send: released at the jump too: {pedal}")


@scenario("armed hook 1 jumps to fight at the end of the phrase")
def _():
    n = Next(gseq.convert(song(), False)[0]); n.open()
    n.run_until(1600, actions={300: lambda n: n.call("gs_arm", a=1, b=0)})
    got = notes(n.music())
    fight = [ms for ms, m in got if m == "92 43 64"]
    check(fight and near(fight[0], 1000), f"fight starts at 1000 ms: {fight}")
    check(sum(1 for _, m in got if m == "91 3c 64") == 1, "explore not restarted")
    offs = [ms for ms, m in got if m == "81 3c 00"]
    check(offs and all(near(ms, 1250) for ms in offs), f"held note released at 1250 ms: {offs}")
    _, carry = n.call("gs_query")
    info = n.mem[SYM["gs_info"]:SYM["gs_info"] + 14]
    check(info[10] == 5 and info[11] >= 1, f"mark 5 seen: last {info[10]}, count {info[11]}")
    check(info[12] == 0, "hook 1 disarmed after use")


def info(n):
    n.call("gs_query")
    return n.mem[SYM["gs_info"]:SYM["gs_info"] + 14]


@scenario("two levels of jump hooks; 128-255 stay armed")
def _():
    n = Next(gseq.convert(song(), False)[0]); n.open()
    n.call("gs_arm", a=1, b=0)
    n.call("gs_arm", a=7, b=0)
    check(list(info(n)[12:14]) == [7, 1], f"armed 7, waiting 1: {list(info(n)[12:14])}")
    n.call("gs_arm", a=0, b=0)
    check(list(info(n)[12:14]) == [0, 0], "A = 0 disarms both")
    track = (vlq(0) + marker("label:a") + vlq(0) + b"\x90\x3C\x64" + vlq(96) + b"\x80\x3C\x00"
             + vlq(0) + marker("jump:200:b") + vlq(0) + marker("jump:0:a")
             + vlq(0) + marker("label:b") + vlq(0) + b"\x90\x40\x64" + vlq(96) + b"\x80\x40\x00"
             + vlq(0) + marker("jump:200:a") + vlq(0) + marker("jump:0:b") + END)
    n = Next(gseq.convert(smf(track), False)[0]); n.open()
    n.run_until(2200, actions={100: lambda n: n.call("gs_arm", a=200, b=0)})
    starts = [(ms, m) for ms, m in notes(n.music()) if m[:2] == "90" and m.endswith("64")]
    order = [m for _, m in starts]
    check(order[:4] == ["90 3c 64", "90 40 64", "90 3c 64", "90 40 64"],
          f"200 stays armed: a, b, a, b ({order[:4]})")
    check(info(n)[12] == 200, "still armed after two jumps")


@scenario("jump at a mark")
def _():
    track = (vlq(0) + marker("label:a") + vlq(0) + b"\x90\x3C\x64" + vlq(48) + marker("mark:9")
             + vlq(48) + b"\x80\x3C\x00" + vlq(0) + marker("jump:3:b") + vlq(0) + marker("jump:0:a")
             + vlq(0) + marker("label:b") + vlq(0) + b"\x90\x40\x64" + vlq(96) + b"\x80\x40\x00"
             + vlq(0) + marker("jump:0:b") + END)
    n = Next(gseq.convert(smf(track), False)[0]); n.open()
    n.run_until(1300, actions={100: lambda n: n.call("gs_jump_at_mark", a=9, c=3)})
    got = notes(n.music())
    b = [ms for ms, m in got if m == "90 40 64"]
    check(b and near(b[0], 500), f"mark 9 at 250 ms arms hook 3; jump at 500 ms: {b}")


def layered():
    """Channel 3 silenced from the start; hook 4 brings it back at 1000 ms."""
    return smf(vlq(0) + marker("layer:0:3:off")
               + vlq(0) + b"\xC2\x10"
               + vlq(0) + b"\x92\x30\x64" + vlq(0) + b"\x91\x3C\x64"
               + vlq(96) + b"\x82\x30\x00" + vlq(0) + b"\x81\x3C\x00"
               + vlq(96) + marker("layer:4:3:on")
               + vlq(0) + b"\x92\x31\x64" + vlq(0) + b"\x91\x3D\x64"
               + vlq(96) + b"\x82\x31\x00" + vlq(0) + b"\x81\x3D\x00" + END)


@scenario("layers: silenced channel drops Note On only; hook brings it back")
def _():
    n = Next(gseq.convert(layered(), False)[0]); n.open(); n.run_until(1700)
    msgs = [(ms, m.hex(" ")) for ms, m in n.music()]
    check(any(m == "b2 7b 00" for _, m in msgs) and any(m == "b2 40 00" for _, m in msgs), "cut sent on channel 3")
    check(not any(m.startswith("92") and not m.endswith("00") for _, m in msgs), "no Note On on channel 3 (hook 4 not armed)")
    check(any(m == "c2 10" for _, m in msgs), "program change still goes out")
    check(any(m == "82 30 00" for _, m in msgs), "Note Off still goes out")
    n = Next(gseq.convert(layered(), False)[0]); n.open()
    n.run_until(1700, actions={100: lambda n: n.call("gs_arm", a=4, b=1)})
    on = [ms for ms, m in notes(n.music()) if m == "92 31 64"]
    check(on and near(on[0], 1000), f"hook 4 armed: channel 3 back at 1000 ms: {on}")
    n = Next(gseq.convert(layered(), False)[0]); n.open()
    n.run_until(800, actions={200: lambda n: n.call("gs_layer", a=2, b=1)})
    check(not any(m == "92 30 64" for _, m in notes(n.music())), "gs_layer: earlier notes stay silent")


def faded():
    return smf(vlq(0) + b"\xB1\x07\x64"
               + b"".join(vlq(0 if i == 0 else 48) + b"\x91\x3C\x64" + vlq(48) + b"\x81\x3C\x00" for i in range(20))
               + END)


@scenario("fade: CC7 goes down in steps to 0, then the layer is silenced")
def _():
    n = Next(gseq.convert(faded(), False)[0]); n.open()
    n.run_until(2500, actions={200: lambda n: n.call("gs_fade", hl=0x0002, a=0, de=640, b=1)})
    msgs = [(ms, m.hex(" ")) for ms, m in n.music()]
    cc7 = [(ms, int(m[-2:], 16)) for ms, m in msgs if m.startswith("b1 07")]
    values = [v for _, v in cc7]
    check(values[0] == 100, f"music CC7 100 first: {values[:3]}")
    check(values[1:] == sorted(values[1:], reverse=True) and values[-1] == 0 and len(values) > 10,
          f"falls in steps to 0: {values}")
    end = [ms for ms, v in cc7 if v == 0][0]
    check(near(end, 200 - n.shift + 640, 10), f"reaches 0 640 ms after the call: {end} ({200 - n.shift} + 640)")
    check(any(m == "b1 7b 00" for ms, m in msgs if ms >= end), "silenced at 0")
    late = [ms for ms, m in msgs if m == "91 3c 64" and ms > end + 10]
    check(not late, f"no Note On after the fade: {late}")


@scenario("part volume hook scales the music's CC7; resume keeps it")
def _():
    track = (vlq(0) + b"\xB1\x07\x64" + vlq(0) + b"\x91\x3C\x64" + vlq(96) + marker("volume:0:2:64")
             + vlq(96) + b"\xB1\x07\x50" + vlq(96) + b"\x81\x3C\x00" + END)
    n = Next(gseq.convert(smf(track), False)[0]); n.open()
    n.run_until(1600, actions={1200: lambda n: n.call("gs_pause", de=n.now & 0xFFFF),
                               1300: lambda n: n.call("gs_resume", de=n.now & 0xFFFF)})
    cc7 = [(ms, int(m.hex()[-2:], 16)) for ms, m in n.music() if m[:2] == b"\xb1\x07"]
    values = [v for _, v in cc7]
    check(values[:3] == [100, 50, 40], f"100, then 100 x 64/127 = 50 at once, then 80 x 64/127 = 40: {values}")
    check(values[-1] == 40, f"resume restores 40, not 80: {values[-2:]}")


@scenario("goto a label: notes cut, the label plays at once")
def _():
    n = Next(gseq.convert(song(), False)[0]); n.open()
    n.run_until(900, actions={300: lambda n: n.call("gs_goto", a=1, de=n.now & 0xFFFF)})
    msgs = [(ms, m.hex(" ")) for ms, m in n.music()]
    cut = [ms for ms, m in msgs if m == "b1 7b 00"]
    fight = [ms for ms, m in msgs if m == "92 43 64"]
    at = 300 - n.shift
    check(cut and near(cut[0], at), f"CC123 at the call ({at} ms): {cut}")
    check(fight and near(fight[0], at, 10), f"fight at once: {fight}")
    a, carry = n.call("gs_goto", a=9, de=n.now & 0xFFFF)
    check(carry and a == SYM["gs_err_label"] if "gs_err_label" in SYM else carry, "unknown label refused")


@scenario("jumps across 8K banks")
def _():
    pad = b"".join(vlq(1) + b"\xF0" + vlq(201) + b"\x7D" + bytes(199) + b"\xF7" for _ in range(60))
    track = (vlq(0) + marker("label:a") + vlq(0) + b"\x90\x3C\x64" + vlq(96) + b"\x80\x3C\x00"
             + vlq(0) + marker("jump:5:b") + vlq(0) + marker("jump:0:a")
             + pad
             + vlq(0) + marker("label:b") + vlq(0) + b"\x90\x40\x64" + vlq(96) + b"\x80\x40\x00"
             + vlq(0) + marker("jump:0:a") + END)
    out, sequence = gseq.convert(smf(track), False)
    decoded = gseq.decode(out)
    b_offset = decoded.labels[1][0]
    check(len(out) > 8192 and b_offset + 32 > 8192, f"label b in the second bank ({b_offset}, {len(out)} bytes)")
    n = Next(out); n.open()
    n.run_until(2700, step=10, actions={100: lambda n: n.call("gs_arm", a=5, b=0)})
    order = [m for _, m in notes(n.music()) if m.endswith("64")]
    check(order[:3] == ["90 3c 64", "90 40 64", "90 3c 64"], f"a, b (second bank), a again: {order[:3]}")


@scenario("demonstration song: calm, hook 1, bridge, fight")
def _():
    out = gseq.convert((args.repo / "src/midi/INTERACT.MID").read_bytes(), False)[0]
    n = Next(out); n.open()
    n.run_until(23000, step=20, actions={5000: lambda n: n.call("gs_arm", a=1, b=0),
                                         4000: lambda n: n.call("gs_fade", hl=0x0018, a=127, de=2000, b=0)})
    msgs = n.music()
    guitar = [ms for ms, m in msgs if m[0] == 0x96 and m[2]]
    check(guitar and abs(guitar[0] - 20000) <= 40, f"fight guitar from 20 s: {guitar[:1]}")
    strings = [ms for ms, m in msgs if m[:2] == b"\xb3\x07"]
    check(len(strings) > 10, f"tension strings faded in ({len(strings)} CC7)")


@scenario("Active Sensing: FE every 250 ms of quiet while playing or paused, none after")
def _():
    # A note held for 2 s, then the end: FE in the quiet, so that a Next reset
    # mid-song (F4) lets the Golem silence the note (docs/programming.md)
    track = vlq(0) + b"\x91\x3C\x64" + vlq(384) + b"\x81\x3C\x00" + END
    n = Next(gseq.convert(smf(track), False)[0]); n.open(); n.run_until(3500)
    msgs = n.messages()
    fe = [ms for ms, m in msgs if m == b"\xfe"]
    other = [ms for ms, m in msgs if m != b"\xfe"]
    off = [ms for ms, m in msgs if m == b"\x81\x3c\x00"][0]
    during = [ms for ms in fe if ms < off]
    check(len(during) >= 6, f"while the note is held: {len(during)} FE")
    gaps = [b - a for a, b in zip(sorted(during + [ms for ms in other if ms < off]), sorted(during + [ms for ms in other if ms < off])[1:])]
    check(all(g <= 255 for g in gaps), f"never more than 250 ms (+ one pump) without a byte: max {max(gaps)}")
    check(all(near(b - a, 250, 6) for a, b in zip(during, during[1:])), f"every 250 ms: {[b - a for a, b in zip(during, during[1:])]}")
    _, _ = n.call("gs_query")
    check(n.mem[SYM["gs_state"]] == SYM["gs_ended"], "the song has ended")
    check(not [ms for ms in fe if ms > off + 5], f"none after the end: {[ms for ms in fe if ms > off + 5]}")

    n = Next(gseq.convert(smf(track), False)[0]); n.open()
    n.run_until(3500, actions={500: lambda n: n.call("gs_pause", de=n.now & 0xFFFF),
                               2000: lambda n: n.call("gs_stop", de=n.now & 0xFFFF)})
    fe = [ms for ms, m in n.messages() if m == b"\xfe"]
    check(len([ms for ms in fe if 600 < ms < 2000]) >= 4, f"paused: still FE ({len([ms for ms in fe if 600 < ms < 2000])})")
    check(not [ms for ms in fe if ms > 2010], f"stopped: none ({[ms for ms in fe if ms > 2010]})")


@scenario("a 1.1 file on the phase 1 library plays linearly")
def _():
    # The phase 1 library as released in 1.3.0 (it was origin/main's until
    # phase 2 was merged, which made this compare phase 2 with itself)
    old = (args.repo / "tools/ci/fixtures/gseq-1.3.0.s").read_text()
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        (d / "gseq.s").write_text(old)
        (d / "t.s").write_text(f'        org $8000\n        include "{args.repo}/include/mt32_api.inc"\n'
                               f'        include "gseq.s"\n')
        subprocess.run([args.sjasmplus, "--zxnext", "--nologo", "--msg=war", "--raw=o.bin", "--sym=o.sym", "t.s"],
                       cwd=d, check=True, capture_output=True)
        image = (d / "o.bin").read_bytes()
        symbols = {}
        for line in (d / "o.sym").read_text().splitlines():
            m = re.match(r"(\S+):\s+EQU\s+0x([0-9A-F]+)", line)
            if m:
                symbols[m.group(1).lower()] = int(m.group(2), 16)
    global IMG, SYM
    saved = IMG, SYM
    IMG, SYM = image, symbols
    try:
        out = gseq.convert(song(), False)[0]
        n = Next(out); n.open(); n.run_until(2300)
        got = [m for _, m in notes(n.music())]
        want = [p.hex(" ") for _, kind, p in gseq.decode(out).records if kind == "midi" and p[0] & 0xE0 == 0x80]
        check(got == want, f"same notes as the file, in order ({len(got)})")
    finally:
        IMG, SYM = saved


sys.exit(1 if fails else 0)
