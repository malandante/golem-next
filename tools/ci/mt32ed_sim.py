"""The Z80 Next of the MT-32 editor's tests: memory with MMU3 paged onto 8K
banks, GOLEM.DRV (WRITE takes 1-16 bytes at random, READ gives up to 16),
esxDOS files in a dictionary, IDE_BANK, the keyboard matrix, NextRegs and the
tilemap palette; a HALT is a frame. The Golem is gparam_model.ModelGolem.

Import it after putting skoolkit on sys.path."""
import random

from skoolkit.simulator import Simulator
from skoolkit import simutils as su

from gparam_model import rom_timbre, MT32_ZONES  # noqa: F401

RET = 0xF800
WINDOW, SLOT = 0x6000, 0x53
NAMES = 0xF900                  # file names for the calls

REGIONS = [  # packed address, length, bank, offset in the bank
    (0x40000, 23, 0, 0x0000),
    (0x0C000, 9 * 16 + 85 * 4, 0, 0x0020),
    (0x10000, 8 * 246, 0, 0x0210),
    (0x14000, 128 * 8, 0, 0x0A00),
    (0x20000, 8192, 1, 0),
    (0x22000, 8192, 2, 0),
]
READ_TOTAL = sum(r[1] for r in REGIONS[:4])   # the memory timbres are read when first looked at


class Next:
    def __init__(self, img, sym, golem, seed):
        self.mem = [0] * 65536
        self.mem[0x8000:0x8000 + len(img)] = list(img)
        self.mem[0x0008] = 0xC9
        self.sym, self.golem, self.rng = sym, golem, random.Random(seed)
        self.banks, self.free = {}, list(range(40, 60))
        self.nr, self.sel = {SLOT: 0}, [0]
        self.files, self.handles = {}, {}
        self.acquired = self.released = False
        self.frames = 0
        nxt = self

        class Ports:
            def read_port(self, regs, port):
                if port == 0x243B: return nxt.sel[0]
                if port == 0x253B: return nxt.nr.get(nxt.sel[0], 0)
                return 0xFF

            def write_port(self, regs, port, value, t=0):
                if port == 0x243B:
                    nxt.sel[0] = value
                elif port == 0x253B:
                    if nxt.sel[0] == SLOT:
                        nxt.page(value)
                    nxt.nr[nxt.sel[0]] = value

        self.sim = Simulator(self.mem)
        self.sim.set_tracer(Ports())
        self.r = self.sim.registers

    # MMU3: the bank's contents swapped in and out of $6000-$7FFF
    def page(self, bank):
        old = self.nr[SLOT]
        if old in self.banks:
            self.banks[old][:] = bytes(self.mem[WINDOW:WINDOW + 8192])
        self.mem[WINDOW:WINDOW + 8192] = list(self.banks.get(bank, bytes(8192)))

    def bank(self, n):
        """Mirror bank n (0-4) as it is now."""
        self.page(self.nr[SLOT])
        return self.banks[self.mem[self.sym["ed_banks"] + n]]

    def mirror_banks(self):
        b = self.sym["ed_banks"]
        return self.mem[b:b + 3]

    def mirror(self, region):
        addr, n, bank, off = REGIONS[region]
        return list(self.bank(bank)[off:off + n])

    def reg16(self, hi, lo):
        return self.r[hi] * 256 + self.r[lo]

    def set16(self, hi, lo, v):
        self.r[hi], self.r[lo] = v >> 8, v & 255

    def rst8(self):
        r, mem = self.r, self.mem
        sp = r[su.SP]
        ret = mem[sp] + 256 * mem[sp + 1]
        fn = mem[ret]
        mem[sp], mem[sp + 1] = (ret + 1) & 255, (ret + 1) >> 8
        r[su.F] &= ~1
        hl, ix = self.reg16(su.H, su.L), self.reg16(su.IXh, su.IXl)
        if fn == 0x92:
            self.drvapi()
        elif fn == 0x94:
            assert self.reg16(su.D, su.E) == 0x01BD and r[su.C] == 7, "IDE_BANK expected"
            reason = r[su.REGISTERS["^L"]]
            if reason == 1:
                if not self.free:
                    return
                b = self.free.pop(0)
                self.banks[b] = bytearray(self.rng.randrange(256) for _ in range(8192))   # not cleared
                r[su.E] = b
                r[su.F] |= 1                           # +3DOS: carry is success
            elif reason == 3:
                b = r[su.REGISTERS["^E"]]
                assert b in self.banks, f"free of bank {b}, not allocated"
                del self.banks[b]
                self.free.append(b)
                r[su.F] |= 1
        elif fn in (0x9A, 0x9B, 0x9D, 0x9E):
            assert fn == 0x9B or ix == hl, "esxDOS: IX and HL differ"
            self.esx(fn, ix)
        else:
            raise AssertionError(f"rst 8 function {fn:02X}")

    def drvapi(self):
        r, mem = self.r, self.mem
        assert r[su.C] == 0x2D
        hl, de = self.reg16(su.H, su.L), self.reg16(su.D, su.E)
        fn = r[su.B]
        if fn == 0:                                 # QUERY
            self.set16(su.B, su.C, 0x4D54)
            self.set16(su.D, su.E, 0x0003)
            self.set16(su.H, su.L, 0x0003)
        elif fn == 1:
            assert not self.acquired
            self.acquired = True
        elif fn == 5:
            assert self.acquired
            self.acquired, self.released = False, True
        elif fn == 2:                               # WRITE
            assert self.acquired and hl >= 0x4000 and self.reg16(su.IXh, su.IXl) == hl
            n = min(de, 16, self.rng.randint(1, 16))
            self.golem.receive(mem[hl:hl + n])
            self.set16(su.B, su.C, n)
        elif fn == 6:                               # READ
            # A NEX: NextZXOS gives the driver IX (HL only from a dot command)
            assert self.acquired and hl >= 0x4000 and self.reg16(su.IXh, su.IXl) == hl
            data = self.golem.take(min(de, 16))
            mem[hl:hl + len(data)] = list(data)
            self.set16(su.B, su.C, len(data))
        else:
            raise AssertionError(f"driver function {fn}")

    def esx(self, fn, ix):
        r, mem = self.r, self.mem
        if fn == 0x9A:                              # F_OPEN
            end = mem.index(0, ix)
            name = bytes(mem[ix:end]).decode()
            mode = r[su.B]
            if mode == 0x01:
                if name not in self.files:
                    r[su.A], r[su.F] = 5, r[su.F] | 1    # not found
                    return
                self.handles[7] = [name, 0]
            else:
                assert mode == 0x0E
                self.files[name] = bytearray()
                self.handles[7] = [name, 0]
            r[su.A] = 7
        elif fn == 0x9B:
            assert r[su.A] in self.handles
            del self.handles[r[su.A]]
        elif fn == 0x9E:                            # F_WRITE
            name, _ = self.handles[r[su.A]]
            n = self.reg16(su.B, su.C)
            assert ix + n <= 0x10000 and not (WINDOW <= ix < WINDOW + 8192)
            self.files[name] += bytes(mem[ix:ix + n])
        elif fn == 0x9D:                            # F_READ
            h = self.handles[r[su.A]]
            data = self.files[h[0]][h[1]:h[1] + self.reg16(su.B, su.C)]
            h[1] += len(data)
            mem[ix:ix + len(data)] = list(data)
            self.set16(su.B, su.C, len(data))

    def call(self, name, **regs):
        r, mem = self.r, self.mem
        for k, v in regs.items():
            if k in ("HL", "DE", "BC"):
                self.set16(getattr(su, k[0]), getattr(su, k[1]), v)
            else:
                r[getattr(su, k)] = v
        r[su.IXh], r[su.IXl] = 0x12, 0x34
        r[su.IYh], r[su.IYl] = 0x5C, 0x3A
        r[su.SP] = 0xF000 - 2
        mem[0xEFFE], mem[0xEFFF] = RET & 255, RET >> 8
        r[su.PC] = self.sym[name]
        steps = 0
        while r[su.PC] != RET:
            pc = r[su.PC]
            if pc == 0x0008:
                self.rst8()
                r[su.PC] = mem[r[su.SP]] + 256 * mem[r[su.SP] + 1]
                r[su.SP] += 2
                continue
            if mem[pc] == 0x76:                     # HALT: a frame
                r[su.PC] = pc + 1
                self.frames += 1
                continue
            self.sim.run()
            steps += 1
            if steps > 60_000_000:
                raise RuntimeError(f"{name}: no return")
        assert self.reg16(su.IXh, su.IXl) == 0x1234, f"{name} did not keep IX"
        assert self.reg16(su.IYh, su.IYl) == 0x5C3A, f"{name} did not keep IY"
        return r[su.A], r[su.F] & 1

    def word(self, name):
        a = self.sym[name]
        return self.mem[a] + 256 * self.mem[a + 1]

    def byte(self, name):
        return self.mem[self.sym[name]]

    def name(self, text):
        self.mem[NAMES:NAMES + len(text) + 1] = list(text.encode()) + [0]
        return NAMES



def model_bytes(golem, addr, n):
    return [golem.mt32mem.get(addr + i, 0) for i in range(n)]


def fill(golem, rng):
    """A state for the Golem: random 7-bit bytes in every zone; parts 1-8 on
    ROM timbres except part 2 (memory 5) and part 7 (memory 40); the rhythm
    keys on rhythm timbres except key 3 (memory 7)."""
    for z, n in MT32_ZONES:
        for i in range(n):
            golem.mt32mem[z + i] = rng.randrange(128)
    for p in range(8):
        golem.mt32mem[0x0C000 + 16 * p] = rng.randrange(2)
    golem.mt32mem[0x0C010], golem.mt32mem[0x0C011] = 2, 5
    golem.mt32mem[0x0C060], golem.mt32mem[0x0C061] = 2, 40
    for k in range(85):
        golem.mt32mem[0x0C090 + 4 * k] = 64 + rng.randrange(30)
    golem.mt32mem[0x0C090 + 4 * 3] = 7
    for p in range(8):
        golem.mt32_reload(p)
    golem.settings[0x21] = 2




# Keys: name -> (half-row index as kb_rows has them, bit mask)
KEYS = {}
for _row, _names in enumerate(["CAPS Z X C V", "A S D F G", "Q W E R T", "1 2 3 4 5",
                               "0 9 8 7 6", "P O I U Y", "ENTER L K J H", "SPACE SYM M N B"]):
    for _bit, _k in enumerate(_names.split()):
        KEYS[_k] = (_row, 1 << _bit)


class UINext(Next):
    """The whole program: the ROM (for its font), the keyboard, the NextRegs
    and the tilemap palette, run a frame at a time."""

    def __init__(self, img, sym, golem, seed, rom):
        super().__init__(img, sym, golem, seed)
        self.mem[0:len(rom)] = list(rom)
        self.held = set()
        self.palette, self.pal_index, self.pal_first = {}, 0, None
        self.midi = []
        self.reset = False
        self.no_driver = False
        self.mouse = [0, 0, 0xFF]                  # Kempston X, Y, buttons and wheel
        nxt = self

        class Ports:
            def read_port(self, regs, port):
                if port == 0x243B: return nxt.sel[0]
                if port == 0x253B: return nxt.nr.get(nxt.sel[0], 0)
                if port == 0xFBDF: return nxt.mouse[0] & 0xFF
                if port == 0xFFDF: return nxt.mouse[1] & 0xFF
                if port == 0xFADF: return nxt.mouse[2] & 0xFF
                if port & 0xFF == 0xFE:
                    v = 0xFF
                    for k in nxt.held:
                        row, mask = KEYS[k]
                        if not (port >> 8) & (1 << row):
                            v &= ~mask
                    return v
                return 0xFF

            def write_port(self, regs, port, value, t=0):
                if port == 0x243B:
                    nxt.sel[0] = value
                elif port == 0x253B:
                    reg = nxt.sel[0]
                    if reg == SLOT:
                        nxt.page(value)
                    elif reg == 0x40:
                        nxt.pal_index, nxt.pal_first = value, None
                    elif reg == 0x44:
                        if nxt.pal_first is None:
                            nxt.pal_first = value
                        else:
                            nxt.palette[nxt.pal_index] = nxt.pal_first << 1 | (value & 1)
                            nxt.pal_index, nxt.pal_first = (nxt.pal_index + 1) & 255, None
                    elif reg == 0x02:
                        nxt.reset = True
                    nxt.nr[reg] = value

        self.sim.set_tracer(Ports())
        self.r[su.PC] = sym["start"]

    def drvapi(self):
        r = self.r
        if self.no_driver and r[su.B] == 0:
            r[su.F] |= 1
            return
        if r[su.B] == 2:                            # WRITE: kept for the checks
            hl, de = self.reg16(su.H, su.L), self.reg16(su.D, su.E)
            state = self.rng.getstate()
            n = min(de, 16, self.rng.randint(1, 16))
            self.rng.setstate(state)
            self.midi += self.mem[hl:hl + n]
        super().drvapi()

    def run(self, frames, keys=()):
        """Runs for a number of frames with those keys held."""
        r, mem = self.r, self.mem
        self.held = set(keys)
        end = self.frames + frames
        steps = 0
        while self.frames < end and not self.reset:
            pc = r[su.PC]
            if pc == 0x0008:
                self.rst8()
                r[su.PC] = mem[r[su.SP]] + 256 * mem[r[su.SP] + 1]
                r[su.SP] += 2
                continue
            if mem[pc] == 0x76:
                r[su.PC] = pc + 1
                self.frames += 1
                continue
            self.sim.run()
            steps += 1
            if steps > 200_000_000:
                raise RuntimeError("no frame")

    def press(self, *keys, frames=3, gap=15):
        """Keys pressed together for some frames, then let go (and time for
        what they started: the waits inside take frames too)."""
        self.run(frames, keys)
        self.run(gap)

    def pointer(self):
        """Where MT32ED has its pointer (sprite pixels)."""
        a = self.sym["ms_x"]
        return self.mem[a] + 256 * self.mem[a + 1], self.mem[self.sym["ms_y"]]

    def move_to(self, x, y):
        """The mouse moved so that the pointer is at x, y (sprite pixels)."""
        while self.pointer() != (x, y):            # a frame reads at most +-127
            px, py = self.pointer()
            self.mouse[0] += max(-100, min(100, x - px))
            self.mouse[1] -= max(-100, min(100, y - py))   # Kempston Y grows upwards
            self.run(1)

    def at_cell(self, row, col):
        """The pointer on a cell (columns as the screen counts them, margin
        included)."""
        self.move_to(col * 4 + 1, row * 8 + 3)

    def click(self, button=2, frames=2, gap=15):
        self.mouse[2] &= ~button
        self.run(frames)
        self.mouse[2] |= button
        self.run(gap)

    def wheel(self, steps, gap=15):
        self.mouse[2] = (self.mouse[2] & 0x0F) | (((self.mouse[2] >> 4) + steps) & 15) << 4
        self.run(gap)

    def cells(self):
        m = self.mem
        return [[(m[0x4400 + (y * 80 + x) * 2], m[0x4400 + (y * 80 + x) * 2 + 1]) for x in range(80)]
                for y in range(32)]

    def text(self):
        out = []
        for row in self.cells():
            out.append("".join(chr(t) if 32 <= t < 127 else "-" if t == 16 else "#" if t == 17 else " "
                               for t, _ in row).rstrip())
        return out

    def pair_at(self, row, col):
        return self.cells()[row][col][1] >> 1

    def render(self, path, sx=1, sy=2):
        """The screen as the Next shows it (640 x 256, pixels half as wide as
        tall), scaled sx x sy."""
        from PIL import Image
        img = Image.new("RGB", (640, 256))
        px = img.load()
        lv = [0, 36, 73, 109, 146, 182, 219, 255]

        def rgb(v):
            return lv[v >> 6 & 7], lv[v >> 3 & 7], lv[v & 7]
        cells = self.cells()
        for y in range(32):
            for x in range(80):
                t, a = cells[y][x]
                bg = rgb(self.palette.get(a & 0xFE, 0))
                ink = rgb(self.palette.get((a & 0xFE) | 1, 0))
                for j in range(8):
                    bits = self.mem[0x4000 + t * 8 + j]
                    for i in range(8):
                        px[x * 8 + i, y * 8 + j] = ink if bits & (0x80 >> i) else bg
        img.resize((640 * sx, 256 * sy), Image.NEAREST).save(path)


def demo_state(golem):
    """A song's set-up as an MT-32 has it: values in range, four timbres of
    our own in memory (the screenshots and the UI tests)."""
    m = golem.mt32mem
    for z, n in MT32_ZONES:
        for i in range(n):
            m[z + i] = 0
    names = ["CaveDrone", "TorchLead", "LowPluck", "Bell Echo"]
    for t, name in enumerate(names):
        for i, c in enumerate(name.ljust(10).encode()):
            m[0x20000 + t * 256 + i] = c
    # group, timbre, key shift, fine, bend, assign, reverb, -, level, pan; reserve
    parts = [(0, 48, 24, 50, 12, 0, 1, 85, 4, 6), (2, 0, 12, 50, 2, 0, 1, 100, 7, 4),
             (2, 1, 24, 53, 2, 0, 1, 90, 9, 4), (2, 2, 12, 50, 2, 0, 0, 100, 2, 3),
             (0, 0, 24, 50, 2, 0, 1, 80, 11, 3), (2, 3, 36, 46, 2, 1, 1, 70, 0, 2),
             (2, 1, 24, 50, 2, 0, 1, 64, 14, 2), (0, 48, 24, 50, 2, 0, 1, 75, 7, 2)]
    for p, (g, t, ks, fine, bend, assign, rev, level, pan, res) in enumerate(parts):
        base = 0x0C000 + 16 * p
        for i, v in enumerate([g, t, ks, fine, bend, assign, rev, 0, level, pan]):
            m[base + i] = v
        m[0x40004 + p] = res
        m[0x4000D + p] = p + 1
    m[0x0C000 + 16 * 8 + 8] = 100
    m[0x4000C], m[0x40015] = 6, 9
    for k in range(85):
        m[0x0C090 + 4 * k] = 64 + k % 30
        m[0x0C091 + 4 * k] = 100
        m[0x0C092 + 4 * k] = 7
        m[0x0C093 + 4 * k] = 1
    m[0x40000], m[0x40001], m[0x40002], m[0x40003], m[0x40016] = 64, 1, 4, 4, 100
    for p in range(8):
        golem.mt32_reload(p)
    golem.settings[0x21] = 2
