"""Runs the ZX Basic binding of the Golem detection library
(src/lib/golemdet.bas) in a Z80 simulator, against the models of GOLEM.DRV
and the Golem in golemdet_model.py.

tests/zxbasic/golemdet_test.bas is compiled with ZX Basic (zxbc) at $8000: it
calls GolemDetect with the frames found at $BFFF and stores the result and
gdStatus at $C000. Every case of test_golemdet.py is run through it, so this
checks the binding (registers, the copy of the status, IX kept for ZX Basic)
as well as the library. The example src/examples/golemchk.bas must compile.

    python3 tools/ci/test_golemdet_bas.py --zxbc zxbc --skoolkit /tmp/skoolkit
"""
import argparse, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--zxbc", default="zxbc")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
args = ap.parse_args()
sys.path.insert(0, str(Path(__file__).resolve().parent))
from golemdet_model import Next, run_cases  # noqa: E402

zxbc = [sys.executable, args.zxbc] if args.zxbc.endswith(".py") else [args.zxbc]
# The library's .s and .inc files are found next to golemdet.bas
include = ["-I", str(args.repo / "src/lib"), "-I", str(args.repo / "include")]
with tempfile.TemporaryDirectory() as t:
    t = Path(t)
    for src, out in (("tests/zxbasic/golemdet_test.bas", "test.bin"), ("src/examples/golemchk.bas", "chk.bin")):
        p = subprocess.run(zxbc + [str(args.repo / src), "-o", str(t / out), "--org=32768", "-f", "bin"] + include,
                           capture_output=True, text=True)
        if p.returncode or not (t / out).exists():
            sys.exit(f"{src} does not compile:\n{p.stdout}{p.stderr}")
    IMG = (t / "test.bin").read_bytes()

fails = 0


def report(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


def make_next(golem, seed, **options):
    return Next(args.skoolkit, IMG, 0x8000, golem, seed=seed, **options)


def detect(nx, frames):
    nx.mem[0xBFFF] = frames
    nx.run(0x8000, sp=0xFF00, IYh=0x5C, IYl=0x3A)
    return nx.mem[0xC000], bytes(nx.mem[0xC001:0xC008]), True


run_cases(make_next, detect, report)
print("all passed" if not fails else f"{fails} failed")
sys.exit(1 if fails else 0)
