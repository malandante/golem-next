"""Models for the Golem detection tests (test_golemdet*.py): GOLEM.DRV behind
RST $08 M_DRVAPI, and the Golem behind the UART.

The driver answers QUERY, ACQUIRE, WRITE (0-16 bytes taken per call, at
random), READ (what has arrived, up to 16, at random sizes) and RELEASE; as in
a NextZXOS program, WRITE and READ take the buffer from IX. A HALT ends a
frame. The Golem answers GET_STATUS as the firmware does (ACCEPTED, then
STATUS) after a delay in frames, or in one of the ways under test.
"""
import random
import sys

STATUS = bytes([0x3F, 0x00, 0x07, 0x01, 0x01, 0x02, 0x00])   # caps, all engines, FluidSynth, new ROM, SF 2
UNKNOWN = b"\x7f" * 7
HEAD = bytes([0xF0, 0x7D, 0x47, 0x4C, 0x4D, 0x01])
RET = 0x7000


class Golem:
    """mode: 'firmware', 'silent', 'accepted', 'error', 'wrong-tt'."""

    def __init__(self, mode="firmware", delay=3, leftovers=b"", noise=False):
        self.mode, self.delay, self.noise, self.leftovers = mode, delay, noise, bytes(leftovers)
        self.rx = bytearray(leftovers)    # bytes waiting for the Next
        self.got = bytearray()            # bytes from the Next
        self.pending = []                 # (frame due, bytes)
        self.frame = 0

    def fresh(self):
        return Golem(self.mode, self.delay, self.leftovers, self.noise)

    def receive(self, data):
        self.got += bytes(data)
        if self.got.endswith(b"\xf7") and self.got.startswith(HEAD) and self.mode != "silent":
            tt, cmd = self.got[6], self.got[7]
            if self.mode == "wrong-tt":
                tt ^= 0x11
            acc = HEAD + bytes([tt, 0x40, cmd, 0xF7])
            if self.mode == "error":
                out = [acc, HEAD + bytes([tt, 0x42, cmd, 0x03, 0xF7])]
            elif self.mode == "accepted":
                out = [acc]
            else:
                out = [acc, HEAD + bytes([tt, 0x43, cmd]) + STATUS + b"\xf7"]
            if self.noise:      # MIDI and an unrelated Golem reply around them
                out = [b"\x90\x3c\x64", HEAD + bytes([tt, 0x41, 0x05, 0x00, 0x50, 0xF7])] + out[:1] + \
                      [b"\xf8\x80\x3c\x00"] + out[1:]
            for i, part in enumerate(out):
                self.pending.append((self.frame + self.delay + i, part))

    def tick(self):
        self.frame += 1
        for due, part in list(self.pending):
            if due <= self.frame:
                self.rx += part
                self.pending.remove((due, part))


class Next:
    """A Z80 with memory `image` at `origin`, the driver and the Golem."""

    def __init__(self, skoolkit, image, origin, golem, driver=True, signature=0x4D54, caps=0x0007,
                 output=0, busy=False, seed=1):
        sys.path.insert(0, skoolkit)
        from skoolkit.simulator import Simulator
        from skoolkit import simutils
        self.su = simutils
        self.mem = [0] * 65536
        self.mem[origin:origin + len(image)] = list(image)
        self.mem[0x0008] = 0xC9
        self.mem[0x0038] = 0xFB     # EI; RETI is not needed: HALT is caught before
        self.mem[0x0039] = 0xC9
        self.golem, self.rng = golem, random.Random(seed)
        self.driver_ok, self.signature, self.caps, self.output, self.busy = driver, signature, caps, output, busy
        self.calls, self.frames, self.ix_hl = [], 0, True
        self.sim = Simulator(self.mem)
        self.r = self.sim.registers

    def drvapi(self):
        su, r, mem = self.su, self.r, self.mem
        sp = r[su.SP]
        ret = mem[sp] + 256 * mem[sp + 1]
        assert mem[ret] == 0x92, "M_DRVAPI expected"
        ret += 1
        mem[sp], mem[sp + 1] = ret & 255, ret >> 8
        fn = r[su.B]
        self.calls.append(fn)
        carry = False
        if not self.driver_ok or r[su.C] != 0x2D:
            carry = True
            r[su.A] = 0
        elif fn == 0:      # QUERY
            r[su.B], r[su.C] = self.signature >> 8, self.signature & 255
            r[su.D], r[su.E] = 0, 3
            r[su.H], r[su.L] = self.output, self.caps & 255
        elif fn == 1:      # ACQUIRE
            if self.busy:
                carry, r[su.A] = True, 1
        elif fn in (2, 6):
            ix = r[su.IXh] * 256 + r[su.IXl]
            hl = r[su.H] * 256 + r[su.L]
            de = r[su.D] * 256 + r[su.E]
            self.ix_hl &= ix == hl
            assert ix >= 0x4000
            if fn == 2:
                n = min(de, 16, self.rng.randint(0, 16))
                self.golem.receive(mem[ix:ix + n])
            else:
                n = min(de, 16, len(self.golem.rx), self.rng.randint(1, 16))
                mem[ix:ix + n] = list(self.golem.rx[:n])
                del self.golem.rx[:n]
            r[su.B], r[su.C] = 0, n
            ix += n
            de -= n
            r[su.H], r[su.L], r[su.D], r[su.E] = ix >> 8, ix & 255, de >> 8, de & 255
        elif fn == 5:      # RELEASE
            pass
        else:
            raise AssertionError(f"driver function {fn}")
        r[su.F] = (r[su.F] | 1) if carry else (r[su.F] & ~1)

    def run(self, pc, sp=0xF000, max_steps=3_000_000, **regs):
        """Calls pc with a return to RET; returns when it gets there."""
        su, r, mem = self.su, self.r, self.mem
        for k, v in regs.items():
            r[getattr(su, k)] = v
        r[su.SP] = sp - 2
        mem[sp - 2], mem[sp - 1] = RET & 255, RET >> 8
        r[su.PC] = pc
        steps = 0
        while r[su.PC] != RET:
            pc = r[su.PC]
            if pc == 0x0008:
                self.drvapi()
            elif mem[pc] == 0x76:          # HALT: a frame goes by
                self.frames += 1
                self.golem.tick()
                r[su.PC] = pc + 1
                continue
            self.sim.run()
            steps += 1
            assert steps < max_steps, "no return"

    def request_ok(self):
        sent = bytes(self.golem.got)
        return len(sent) == 9 and sent[:6] == HEAD and sent[6] < 128 and sent[7:] == b"\x00\xf7"


CASES = [
    # name, golem, Next options, frames, result, status, first driver calls
    ("no driver", Golem(), dict(driver=False), 10, 0, UNKNOWN, [0]),
    ("another driver's signature", Golem(), dict(signature=0x4142), 10, 0, UNKNOWN, [0]),
    ("joystick output: external synth", Golem(), dict(output=0xA1), 10, 3, UNKNOWN, [0]),
    ("driver without receive", Golem(), dict(caps=0x0001), 10, 1, UNKNOWN, [0]),
    ("driver held by another program", Golem(), dict(busy=True), 10, 4, UNKNOWN, [0, 1]),
    ("a Golem", Golem(), {}, 10, 2, STATUS, [0, 1]),
    ("a Golem, answer at once", Golem(delay=0), {}, 10, 2, STATUS, None),
    ("a Golem, leftovers waiting and MIDI around the answer",
     Golem(leftovers=HEAD + b"\x00\x43\x00" + bytes(7) + b"\xf7" + b"\x90\x40\x40" * 6, noise=True),
     {}, 10, 2, STATUS, None),
    ("a Golem that only acknowledges", Golem("accepted"), {}, 10, 2, UNKNOWN, None),
    ("an old firmware: ERROR", Golem("error"), {}, 10, 2, UNKNOWN, None),
    ("nothing answers", Golem("silent"), {}, 10, 1, UNKNOWN, None),
    ("a reply to another transaction", Golem("wrong-tt"), {}, 10, 1, UNKNOWN, None),
    ("answer later than the wait", Golem(delay=8), {}, 5, 1, UNKNOWN, None),
    ("answer within a longer wait", Golem(delay=120), {}, 150, 2, STATUS, None),
]


def run_cases(make_next, detect, report):
    """make_next(golem, seed, **options) -> Next; detect(nx, frames) -> (A,
    status, kept). report(ok, text)."""
    for name, golem, options, frames, want, want_status, calls in CASES:
        for seed in (1, 2, 3):
            nx = make_next(golem.fresh(), seed, **options)
            a, status, kept = detect(nx, frames)
            ok = a == want and status == want_status and kept and nx.ix_hl
            if calls is not None:
                ok &= nx.calls[:len(calls)] == calls
            acquired = 1 in nx.calls and not options.get("busy")
            ok &= (nx.calls.count(5) == 1) == acquired            # RELEASE after every ACQUIRE
            ok &= nx.frames <= frames
            if want in (1, 2) and 2 in nx.calls:
                ok &= nx.request_ok()
            report(ok, f"{name} [seed {seed}]: A={a} status={status.hex(' ')} frames={nx.frames} "
                       f"calls={nx.calls} sent={bytes(nx.golem.got).hex(' ')}")
    nx = make_next(Golem("silent"), 1)
    a, _, _ = detect(nx, 0)
    report(a == 1 and nx.frames == 25, f"0 frames waits the default 25: {nx.frames}")
