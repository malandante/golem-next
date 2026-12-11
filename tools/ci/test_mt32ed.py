"""Checks the MT-32 editor's engine (src/apps/mt32ed/model.s) in a Z80 simulator.

The engine runs against the model of the Golem in gparam_model.py (area 00 as
the MT-32's memory, with Munt's reload of a part's timbre, and area 04's ROM
timbres), through a model of GOLEM.DRV (WRITE takes 1-16 bytes at random,
READ gives up to 16), of esxDOS (files in a dictionary) and of IDE_BANK (8K
banks seen through MMU3). A HALT is one frame.

Checks: opening (banks allocated and cleared, the driver acquired), reading
the whole state and the ROM set, writing a value, a part that changes timbre
(its temporary timbre read back), a memory timbre written also to the parts
that use it, copying a ROM preset to memory, the ROM names (with timbres the
Golem does not have), .SYX saved with the song's set-up and with everything
(each DT1 checked against the model), .MID (SMF 0: deltas, track length, the
empty bar), .SYX loaded into another Golem (and messages skipped, a bad
checksum, a missing file), and closing.

    python3 tools/ci/test_mt32ed.py --sjasmplus /tmp/sjasmplus/sjasmplus --skoolkit /tmp/skoolkit
"""
import argparse, random, re, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--sjasmplus", default="sjasmplus")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--seeds", default="1,2")
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
args = ap.parse_args()
sys.path.insert(0, args.skoolkit)
from skoolkit.simulator import Simulator  # noqa: E402
from skoolkit import simutils as su  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gparam_model import ModelGolem, rom_timbre, MT32_ZONES  # noqa: E402

from mt32ed_sim import Next, REGIONS, READ_TOTAL, RET, NAMES, model_bytes, fill  # noqa: E402


def build():
    with tempfile.TemporaryDirectory() as t:
        t = Path(t)
        (t / "test.s").write_text(
            "        org $8000\nGP_MAX_DATA equ 256\n"
            f'        include "{args.repo}/include/mt32_api.inc"\n'
            f'        include "{args.repo}/src/apps/mt32ed/model.s"\n'
            f'        include "{args.repo}/src/lib/gparam.s"\n'
            # The progress hook: counts its calls and keeps the last HL
            "hook:   ld (hook_hl),hl\n        ld hl,(hook_n)\n        inc hl\n        ld (hook_n),hl\n        ret\n"
            "hook_hl: dw 0\nhook_n: dw 0\n")
        r = subprocess.run([args.sjasmplus, "--zxnext", "--nologo", "--msg=war", "--raw=o.bin", "--sym=o.sym",
                            "test.s"], cwd=t, capture_output=True, text=True)
        if r.returncode:
            sys.exit(r.stdout + r.stderr)
        img = (t / "o.bin").read_bytes()
        sym = {}
        for line in (t / "o.sym").read_text().splitlines():
            m = re.match(r"(\S+):\s+EQU\s+0x([0-9A-F]+)", line)
            if m:
                sym[m.group(1).lower()] = int(m.group(2), 16)
    assert 0x8000 + len(img) < RET, "the engine reaches the test's area"
    return img, sym


fails = 0


def check(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


def parse_dt1(data):
    """The DT1 messages of a .SYX: (packed address, data), checking each."""
    out, i = [], 0
    while i < len(data):
        assert data[i] == 0xF0, f"F0 expected at {i}"
        j = data.index(0xF7, i)
        m = data[i:j + 1]
        assert list(m[1:5]) == [0x41, 0x10, 0x16, 0x12], "DT1 to unit 17"
        assert sum(m[5:-1]) & 0x7F == 0, "checksum"
        out.append((m[5] << 14 | m[6] << 7 | m[7], list(m[8:-2])))
        i = j + 1
    return out


def dt1(addr, data):
    body = [(addr >> 14) & 127, (addr >> 7) & 127, addr & 127] + list(data)
    return bytes([0xF0, 0x41, 0x10, 0x16, 0x12] + body + [(-sum(body)) & 0x7F, 0xF7])


def varlen(b, i):
    n = 0
    while True:
        n = n << 7 | (b[i] & 127)
        i += 1
        if b[i - 1] < 128:
            return n, i


def suite(seed):
    rng = random.Random(seed)
    img, sym = build()
    golem = ModelGolem()
    golem.rom_count = 158
    fill(golem, rng)
    nx = Next(img, sym, golem, seed)
    tag = f"[seed {seed}]"

    a, c = nx.call("ed_open")
    banks = nx.mirror_banks()
    check(not c and nx.acquired and len(set(banks)) == 3 and all(b in nx.banks for b in banks),
          f"{tag} ed_open: driver acquired, three banks")
    check(all(not any(nx.bank(i)) for i in range(3)), f"{tag} ed_open: the banks cleared")

    # The MT-32 engine before the first read (the editor's start, main.s)
    golem.engine = 1
    a, c = nx.call("ed_engine_mt32")
    check(not c and golem.engine == 0 and golem.engine_switches == 1,
          f"{tag} ed_engine_mt32: General MIDI active, the MT-32 engine asked for and on")
    a, c = nx.call("ed_engine_mt32")
    check(not c and golem.engine_switches == 1, f"{tag} ed_engine_mt32: already on, nothing switched")
    golem.set_param = False
    golem.engine = 2
    a, c = nx.call("ed_engine_mt32")
    check(not c and golem.engine == 0, f"{tag} ed_engine_mt32: a firmware without SET_PARAM is asked too")
    golem.set_param = True
    golem.silent = True
    frames = nx.frames
    a, c = nx.call("ed_engine_mt32")
    waited = nx.frames - frames
    check(c and a == 0x46 and waited <= 60,   # ED_ERR_NOANSWER
          f"{tag} ed_engine_mt32: no Golem gives up in {waited} frames")
    golem.silent = False

    # Reading everything
    hook = sym["hook"]
    nx.mem[sym["ed_progress"]:sym["ed_progress"] + 2] = [hook & 255, hook >> 8]
    frames = nx.frames
    a, c = nx.call("ed_read_all")
    ok = not c and all(nx.mirror(i) == model_bytes(golem, REGIONS[i][0], REGIONS[i][1]) for i in range(4))
    check(ok, f"{tag} ed_read_all: the mirror is the MT-32's memory but its memory timbres ({READ_TOTAL} bytes, "
              f"{nx.frames - frames} frames)")
    check(nx.word("hook_hl") == READ_TOTAL and nx.word("hook_n") == sum(-(-r[1] // 256) for r in REGIONS[:4]),
          f"{tag} progress: {nx.word('hook_n')} calls, the last with {nx.word('hook_hl')}")
    check(not any(nx.mirror(4)) and not any(nx.mirror(5)), f"{tag} ed_read_all: no memory timbre read yet")

    # A memory timbre is read the first time something looks at it; a name alone, its name
    t40 = model_bytes(golem, 0x22000 + 8 * 256, 246)
    reads = len(golem.frames)
    a, c = nx.call("ed_name", A=2, C=40)
    name_reads = len(golem.frames) - reads
    check(bytes(nx.mem[nx.sym["ed_name_buf"]:nx.sym["ed_name_buf"] + 10]) == bytes(t40[:10])
          and nx.mirror(5)[8 * 256:8 * 256 + 10] == t40[:10] and not any(nx.mirror(5)[8 * 256 + 10:9 * 256])
          and name_reads == 1, f"{tag} ed_name of I41: only its name read, one request")
    nx.call("ed_name", A=2, C=40)
    a, c = nx.call("ed_get", A=5, HL=8 * 256 + 100)
    got = nx.mirror(5)[8 * 256:8 * 256 + 246]
    orig = list(nx.bank(4)[8 * 256:8 * 256 + 246])
    check(len(golem.frames) - reads == 2 and a == t40[100] and got == t40 and orig == t40,
          f"{tag} ed_get in I41: the whole timbre read then (once), in the mirror and in the copy as loaded")
    check(nx.byte("ed_cm") == 1, f"{tag} ROM set CM-32L seen")
    golem.settings[0x21] = 1
    a, c = nx.call("ed_read_romset")
    check(not c and nx.byte("ed_cm") == 0, f"{tag} ROM set new MT-32 seen")
    nx.mem[sym["ed_progress"]:sym["ed_progress"] + 2] = [0, 0]

    # One value
    golem.mt32_writes.clear()
    a, c = nx.call("ed_put", A=0, HL=0x16, C=80)
    check(not c and golem.mt32_writes == [(0x40016, [80])] and nx.mirror(0)[0x16] == 80,
          f"{tag} ed_put: master volume 80 written and in the mirror")

    # Part 4 to memory timbre 9: its temporary timbre follows
    golem.mt32_writes.clear()
    nx.call("ed_put", A=1, HL=16 * 3, C=2)
    a, c = nx.call("ed_put", A=1, HL=16 * 3 + 1, C=9)
    tmem9 = model_bytes(golem, 0x20000 + 9 * 256, 246)
    check(not c and nx.mirror(2)[3 * 246:4 * 246] == tmem9 == model_bytes(golem, 0x10000 + 3 * 246, 246),
          f"{tag} part 4 to memory timbre 10: its timbre read back")

    # Memory timbre 5 (part 2 uses it): PCM wave of partial 1
    golem.mt32_writes.clear()
    a, c = nx.call("ed_put", A=4, HL=5 * 256 + 0x0E + 5, C=42)
    check(not c and golem.mt32_writes == [(0x20000 + 5 * 256 + 0x13, [42]), (0x10000 + 246 + 0x13, [42])],
          f"{tag} memory timbre 6 written, and part 2's timbre with it")
    check(nx.mirror(4)[5 * 256 + 0x13] == 42 and nx.mirror(2)[246 + 0x13] == 42,
          f"{tag} both in the mirror")
    golem.mt32_writes.clear()
    nx.call("ed_put", A=4, HL=5 * 256 + 250, C=1)
    check(golem.mt32_writes == [(0x20000 + 5 * 256 + 250, [1])], f"{tag} the padding: no part's timbre written")

    # A ROM preset to memory timbre 40 (bank 2; part 7 uses it)
    golem.mt32_writes.clear()
    a, c = nx.call("ed_copy_rom", A=70, C=40)
    rom = rom_timbre(70)[:246]
    check(not c and model_bytes(golem, 0x20000 + 40 * 256, 246) == rom == nx.mirror(5)[8 * 256:8 * 256 + 246]
          and model_bytes(golem, 0x10000 + 6 * 246, 246) == rom == nx.mirror(2)[6 * 246:7 * 246],
          f"{tag} ed_copy_rom: B07 to memory timbre 41, and to part 7")

    # ROM names
    nx.mem[sym["ed_progress"]:sym["ed_progress"] + 2] = [hook & 255, hook >> 8]
    a, c = nx.call("ed_rom_names")
    names = nx.bank(0)[0x0E00:0x0E00 + 1920]
    ok = all(names[n * 10:n * 10 + 10] == (bytes(rom_timbre(n)[:10]) if n < 158 else b"-" * 10) for n in range(192))
    check(not c and ok and nx.word("hook_hl") == 192, f"{tag} ed_rom_names: 158 names, 34 not there")
    nx.mem[sym["ed_progress"]:sym["ed_progress"] + 2] = [0, 0]
    for group, number, want in [(0, 3, rom_timbre(3)[:10]), (1, 3, rom_timbre(67)[:10]),
                                (3, 5, rom_timbre(133)[:10]),
                                (2, 40, bytes(rom[:10])), (2, 9, bytes(tmem9[:10]))]:
        nx.call("ed_name", A=group, C=number)
        hl = nx.reg16(su.H, su.L)
        check(bytes(nx.mem[hl:hl + 10]) == bytes(want), f"{tag} ed_name group {group} number {number}")

    # .SYX: the song's set-up
    state = {r: model_bytes(golem, REGIONS[r][0], REGIONS[r][1]) for r in range(6)}
    tmem = lambda n: state[4 + n // 32][(n % 32) * 256:(n % 32) * 256 + 246]  # noqa: E731
    parts = state[1]
    a, c = nx.call("syx_save", A=0, HL=nx.name("SONG.SYX"))
    used = sorted({5, 9, 40, 7})
    want = [(0x20000 + n * 256, tmem(n)) for n in used] + [(0x0C000, parts[:256]), (0x0C100, parts[256:]),
                                                          (0x40000, state[0])]
    got = parse_dt1(nx.files.get("SONG.SYX", b""))
    check(not c and got == want, f"{tag} syx_save set-up: timbres {[n + 1 for n in used]}, parts, rhythm, "
                                 f"system ({len(nx.files['SONG.SYX'])} bytes)")
    check(not nx.handles, f"{tag} the file closed")

    # .SYX: everything
    a, c = nx.call("syx_save", A=1, HL=nx.name("ALL.SYX"))
    want_all = [(0x20000 + n * 256, tmem(n)) for n in range(64)] + \
        [(0x14000 + i * 256, state[3][i * 256:i * 256 + 256]) for i in range(4)] + want[-3:]
    got = parse_dt1(nx.files.get("ALL.SYX", b""))
    check(not c and got == want_all, f"{tag} syx_save everything: {len(got)} messages, "
                                     f"{len(nx.files['ALL.SYX'])} bytes")

    # .MID
    a, c = nx.call("mid_save", A=0, HL=nx.name("SONG.MID"))
    m = bytes(nx.files.get("SONG.MID", b""))
    ok = not c and m[:14] == b"MThd\0\0\0\6\0\0\0\1\x01\xF4" and m[14:18] == b"MTrk"
    ok = ok and int.from_bytes(m[18:22], "big") == len(m) - 22
    syx = nx.files["SONG.SYX"]
    msgs = [syx[i:syx.index(0xF7, i) + 1] for i in range(len(syx)) if syx[i] == 0xF0]
    i, t, events, ends = 22, 0, [], None
    try:
        while i < len(m):
            d, i = varlen(m, i)
            t += d
            if m[i] == 0xFF:
                kind, n = m[i + 1], m[i + 2]
                events.append((t, "meta", kind, bytes(m[i + 3:i + 3 + n])))
                if kind == 0x2F:
                    ends = t
                i += 3 + n
            else:
                assert m[i] == 0xF0
                n, j = varlen(m, i + 1)
                events.append((t, "sysex", bytes([0xF0]) + m[j:j + n]))
                i = j + n
    except (AssertionError, IndexError):
        ok = False
    sysex = [e for e in events if e[1] == "sysex"]
    want_t, at = [], 0
    for s in msgs:
        want_t.append(at)
        at += -(-len(s) * 1000 // 3125) + 40
    bar_end = -(-at // 2000) * 2000 + 2000
    ok = ok and [e[2] for e in sysex] == msgs and [e[0] for e in sysex] == want_t
    ok = ok and events[0][:3] == (0, "meta", 0x51) and events[0][3] == bytes([7, 0xA1, 0x20]) and ends == bar_end
    check(ok, f"{tag} mid_save: {len(sysex)} SysEx at {want_t[:3]}... ms, music from {at} ms, "
              f"end at {ends} ms ({len(m)} bytes)")

    # Loading everything into another Golem
    golem2 = ModelGolem()
    fill(golem2, random.Random(seed + 100))
    nx.golem = golem2
    frames = nx.frames
    a, c = nx.call("syx_load", HL=nx.name("ALL.SYX"))
    load_frames = nx.frames - frames
    ok = not c
    for r in (0, 1, 3, 4, 5):
        addr, n = REGIONS[r][:2]
        mine = model_bytes(golem2, addr, n)
        if r >= 4:  # the padding of each timbre is not in the file
            ok = ok and all(mine[k * 256:k * 256 + 246] == state[r][k * 256:k * 256 + 246] for k in range(32))
            ok = ok and all(nx.mirror(r)[k * 256:k * 256 + 246] == state[r][k * 256:k * 256 + 246]
                            for k in range(32))
        else:
            ok = ok and mine == state[r] and nx.mirror(r) == state[r]
    ok = ok and nx.mirror(2) == model_bytes(golem2, 0x10000, 8 * 246)
    check(ok, f"{tag} syx_load: the other Golem and the mirror have the state saved")
    check(nx.byte("ed_skipped") == 0 and not nx.handles,
          f"{tag} syx_load: nothing skipped, file closed ({golem2.rx_count} bytes sent, {golem2.tx_count} "
          f"received, {load_frames} frames)")

    nx.files["ODD.SYX"] = bytearray(b"\xF0\x41\x10\x42\x12\x40\x00\x7F\x00\x41\xF7"   # GS reset
                                    + dt1(0x80000, b"HELLO") + dt1(0x40000 + 0x16, [33]))
    a, c = nx.call("syx_load", HL=nx.name("ODD.SYX"))
    check(not c and nx.byte("ed_skipped") == 2 and golem2.mt32mem[0x40016] == 33,
          f"{tag} syx_load: a GS SysEx and a display DT1 skipped, the rest written")
    bad = bytearray(dt1(0x40000, [1, 2, 3]))
    bad[-2] ^= 1
    nx.files["BAD.SYX"] = bad
    a, c = nx.call("syx_load", HL=nx.name("BAD.SYX"))
    check(c and a == 0x45 and not nx.handles, f"{tag} syx_load: a bad checksum gives ED_ERR_FORMAT")
    a, c = nx.call("syx_load", HL=nx.name("NONE.SYX"))
    check(c and a == 0x44 and nx.byte("ed_file_err") == 5, f"{tag} syx_load: a missing file gives ED_ERR_FILE")

    a, c = nx.call("ed_close")
    check(not c and nx.released and not nx.banks, f"{tag} ed_close: banks freed, driver released")


for s in args.seeds.split(","):
    suite(int(s))
print("all passed" if not fails else f"{fails} failed")
sys.exit(1 if fails else 0)
