"""Runs the C binding of the Golem detection library (src/lib/z88dk) in a Z80
simulator, against the models of GOLEM.DRV and the Golem in golemdet_model.py.

tests/c/golemdet_test.c is compiled by z88dk (zcc +zxn, sccz80) to assembler
and linked by z88dk's z80asm at $8000 with src/lib/z88dk/golemdet.asm and a
start-up that only calls test(): no C library is needed. test() calls
golem_detect with the frames found at $BFFF and stores the result and
golem_status at $C000. Every case of test_golemdet.py is run through it, so
this checks the binding (fastcall argument and result) and that golemdet.s
assembles with z80asm.

    python3 tools/ci/test_golemdet_c.py --z88dk /path/to/z88dk --skoolkit /tmp/skoolkit
"""
import argparse, os, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--z88dk", type=Path, required=True, help="z88dk folder (with bin/ and lib/config/)")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
args = ap.parse_args()
sys.path.insert(0, str(Path(__file__).resolve().parent))
from golemdet_model import Next, run_cases  # noqa: E402

env = dict(os.environ, ZCCCFG=str(args.z88dk / "lib/config"),
           PATH=f"{args.z88dk / 'bin'}{os.pathsep}{os.environ['PATH']}")
lib = args.repo / "src/lib"
with tempfile.TemporaryDirectory() as t:
    t = Path(t)
    (t / "start.asm").write_text("        SECTION code_start\n        EXTERN _test\n"
                                 "        org $8000\n        jp _test\n")
    steps = [
        ["zcc", "+zxn", "-clib=classic", "-compiler=sccz80", f"-I{lib / 'z88dk'}", "-S",
         str(args.repo / "tests/c/golemdet_test.c"), "-o", "test.asm"],
        ["z88dk-z80asm", f"-I{args.z88dk / 'lib'}", f"-I{lib}", f"-I{args.repo / 'include'}", "-b",
         "-o=prog.bin", "start.asm", "test.asm", str(lib / "z88dk/golemdet.asm")],
    ]
    for cmd in steps:
        p = subprocess.run(cmd, cwd=t, env=env, capture_output=True, text=True)
        if p.returncode:
            sys.exit(f"{' '.join(cmd)}:\n{p.stdout}{p.stderr}")
    IMG = (t / "prog_code_start.bin").read_bytes()

fails = 0


def report(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


def make_next(golem, seed, **options):
    return Next(args.skoolkit, IMG, 0x8000, golem, seed=seed, **options)


def detect(nx, frames):
    su, r = nx.su, nx.r
    nx.mem[0xBFFF] = frames
    nx.run(0x8000, sp=0xFF00, IXh=0x12, IXl=0x34, IYh=0x5C, IYl=0x3A)
    kept = (r[su.IXh], r[su.IXl], r[su.IYh], r[su.IYl]) == (0x12, 0x34, 0x5C, 0x3A)
    return nx.mem[0xC000], bytes(nx.mem[0xC001:0xC008]), kept


run_cases(make_next, detect, report)
print("all passed" if not fails else f"{fails} failed")
sys.exit(1 if fails else 0)
