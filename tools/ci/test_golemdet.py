"""Checks the Golem detection library (src/lib/golemdet.s) in a Z80 simulator,
against the models of GOLEM.DRV and the Golem in golemdet_model.py.

Checks every result (GD_NONE, GD_SILENT, GD_GOLEM, GD_EXTERNAL, GD_BUSY), the
exact request, the status copied, leftovers in the receive FIFO, MIDI and
other replies mixed in, a wrong transaction, an old firmware that answers
ERROR, the wait in frames (given and default), RELEASE after every ACQUIRE,
carry clear, and IX and IY kept.

    python3 tools/ci/test_golemdet.py --sjasmplus /tmp/sjasmplus/sjasmplus --skoolkit /tmp/skoolkit
"""
import argparse, re, subprocess, sys, tempfile
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--sjasmplus", default="sjasmplus")
ap.add_argument("--skoolkit", default="/tmp/skoolkit")
ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent.parent)
args = ap.parse_args()
sys.path.insert(0, str(Path(__file__).resolve().parent))
from golemdet_model import Next, run_cases  # noqa: E402

with tempfile.TemporaryDirectory() as t:
    t = Path(t)
    (t / "test.s").write_text(
        "        org $8000\n"
        f'        include "{args.repo}/include/mt32_api.inc"\n'
        f'        include "{args.repo}/include/golem_api.inc"\n'
        f'        include "{args.repo}/src/lib/golemdet.s"\n')
    subprocess.run([args.sjasmplus, "--zxnext", "--nologo", "--msg=war", "--raw=o.bin", "--sym=o.sym", "test.s"],
                   cwd=t, check=True, capture_output=True)
    IMG = (t / "o.bin").read_bytes()
    SYM = {}
    for line in (t / "o.sym").read_text().splitlines():
        m = re.match(r"(\S+):\s+EQU\s+0x([0-9A-F]+)", line)
        if m:
            SYM[m.group(1).lower()] = int(m.group(2), 16)

fails = 0


def report(ok, text):
    global fails
    fails += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {text}")


def make_next(golem, seed, **options):
    return Next(args.skoolkit, IMG, 0x8000, golem, seed=seed, **options)


def detect(nx, frames):
    su, r = nx.su, nx.r
    nx.run(SYM["gd_detect"], B=frames, IXh=0x12, IXl=0x34, IYh=0x5C, IYl=0x3A, F=1)
    kept = (r[su.IXh], r[su.IXl], r[su.IYh], r[su.IYl]) == (0x12, 0x34, 0x5C, 0x3A) and not r[su.F] & 1
    status = bytes(nx.mem[SYM["gd_status"]:SYM["gd_status"] + 7])
    return r[su.A], status, kept


run_cases(make_next, detect, report)
print("all passed" if not fails else f"{fails} failed")
sys.exit(1 if fails else 0)
