#!/usr/bin/env python3
"""Build the golem-next SD package: binaries, docs, SHA256SUMS and a zip.

Assembles every shipped binary from a clean copy of src/ and include/, with
sjasmplus (CI, Linux) or SNasm (Windows, NextBuild), lays out the files the
way they go on the SD card and writes SHA256SUMS. The zip has fixed dates and
a fixed order, so the same sources and assembler give the same zip.

    python tools/release/build_release.py --version 1.0.0 --out dist
    python tools/release/build_release.py --assembler snasm --assembler-path SNasm.exe

Both assemblers must give the same binaries; compare the two SHA256SUMS.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
ZIP_DATE = (2026, 1, 1, 0, 0, 0)
DOTS = ("GOLEM", "MT32", "GM", "OPL3", "GSQ", "MIDIMON", "GPARAM")
GOLEM_DOTS = ("GOLEM", "MT32", "GM", "OPL3")  # one source, with an overlay
SLOTS = ("4000", "6000", "8000", "A000", "C000", "E000")
DOCS = {
    "docs/quickstart.md": "docs/user/quickstart.md",
    "docs/inicio-rapido.md": "docs/user/inicio-rapido.md",
    "docs/img/golem-link/1-zero.jpg": "docs/user/img/golem-link/1-zero.jpg",
    "docs/img/golem-link/2-rivet.jpg": "docs/user/img/golem-link/2-rivet.jpg",
    "docs/img/golem-link/3-zero-out.jpg": "docs/user/img/golem-link/3-zero-out.jpg",
    "docs/img/golem-link/4-golem-link.jpg": "docs/user/img/golem-link/4-golem-link.jpg",
    "docs/img/golem-link/5-open.jpg": "docs/user/img/golem-link/5-open.jpg",
    "docs/img/golem-link/6-board-screws.jpg": "docs/user/img/golem-link/6-board-screws.jpg",
    "docs/img/golem-link/7-base-screws.jpg": "docs/user/img/golem-link/7-base-screws.jpg",
    "docs/guide.md": "docs/user/guide.md",
    "docs/programming.md": "docs/programming.md",
    "docs/guia.md": "docs/user/guia.md",
    "docs/engines.md": "docs/user/engines.md",
    "docs/motores.md": "docs/user/motores.md",
    "docs/gseq.md": "docs/m6-gseq.md",
    "docs/driver-api.md": "docs/driver-api.md",
    "docs/golem-protocol.md": "docs/mt32-pi-control.md",
    "docs/sound-params.md": "docs/sound-params.md",
    "docs/interactive.md": "docs/m6-interactive.md",
    "docs/es/gseq.md": "docs/es/m6-gseq.md",
    "docs/es/driver-api.md": "docs/es/driver-api.md",
    "docs/es/golem-protocol.md": "docs/es/mt32-pi-control.md",
    "docs/es/sound-params.md": "docs/es/sound-params.md",
    "docs/es/interactive.md": "docs/es/m6-interactive.md",
    "LICENSE": "LICENSE",
    "RELEASE_NOTES.md": "RELEASE_NOTES.md",
}
LIB_SOURCES = {
    "lib/gseq.bas": "src/lib/gseq.bas",
    "lib/gseq.s": "src/lib/gseq.s",
    "lib/mt32_api.inc": "include/mt32_api.inc",
    "lib/golem_api.inc": "include/golem_api.inc",
    "lib/midiin.s": "src/lib/midiin.s",
    "lib/midiin.bas": "src/lib/midiin.bas",
    "lib/gparam.s": "src/lib/gparam.s",
    "lib/gparam.bas": "src/lib/gparam.bas",
    "lib/golemdet.s": "src/lib/golemdet.s",
    "lib/golemdet.bas": "src/lib/golemdet.bas",
    "lib/z88dk/golemdet.h": "src/lib/z88dk/golemdet.h",
    "lib/z88dk/golemdet.asm": "src/lib/z88dk/golemdet.asm",
    "examples/midimon.bas": "src/examples/midimon.bas",
    "examples/golemchk.bas": "src/examples/golemchk.bas",
    "tools/gseq.py": "tools/host/gseq.py",
    "tools/golembank.py": "tools/host/golembank.py",
    "midi/DRY.MID": "src/midi/DRY.MID",
    "midi/EFFECTS.MID": "src/midi/EFFECTS.MID",
    "midi/SUGARPLM.MID": "src/midi/SUGARPLM.MID",
    "midi/INTERACT.MID": "src/midi/INTERACT.MID",
    "docs/guides/GOLEM.GDE": "src/guide/GOLEM.GDE",
}

README = """golem-next {version}
{rule}

MIDI driver, commands and music library for the ZX Spectrum Next, for a
Golem (Raspberry Pi with the Golem firmware, based on mt32-pi) or any MIDI
synthesiser.

Start here: docs/quickstart.md (in Spanish docs/inicio-rapido.md), from the
cable to the first sound. Full guide: docs/guide.md (docs/guia.md). The sound
engines: docs/engines.md (docs/motores.md).

Install:

  nextzxos/GOLEM.DRV   -> c:/nextzxos/GOLEM.DRV
  dot/GOLEM, MT32, GM, OPL3 -> c:/dot/
  dot/GSQ, MIDIMON, GPARAM -> c:/dot/
  apps/MT32ED.NEX      -> anywhere on the card (the MT-32 editor)
  docs/guides/GOLEM.GDE -> c:/docs/guides/   (help on the Next: .guide golem)

  .install "c:/nextzxos/GOLEM.DRV"
  .golem status
  .golem play song.mid      (.mt32 / .gm / .opl3 first select that engine)

lib/    GSEQ library banks (GSEQ4000.BIN ... GSEQE000.BIN, one per slot),
        the ZX Basic binding gseq.bas and the assembler source; the MIDI
        input library midiin.bas / midiin.s (reading a keyboard); the
        sound-parameter library banks (GPAR4000.BIN ... GPARE000.BIN),
        gparam.bas and its source gparam.s; Golem detection for a
        program choosing its music: golemdet.s (assembler), golemdet.bas
        (ZX Basic) and z88dk/ (C).
examples/ midimon.bas, a MIDI monitor, and golemchk.bas, the detection
        (ZX Basic).
tools/  gseq.py, the MIDI to GSEQ converter, and golembank.py, OPL3 banks
        and .SBI instruments (Python 3).
midi/   SUGARPLM.MID, a demo: Tchaikovsky's Dance of the Sugar-Plum Fairy,
        sequenced by Javier Aguilar: .gm play c:/midi/SUGARPLM.MID
        DRY.MID turns FluidSynth reverb and chorus off (keyboard playing),
        EFFECTS.MID back to normal: .golem play DRY.MID
        INTERACT.GSQ: interactive music demo for General MIDI (.golem engine
        fluidsynth, then .gsq INTERACT.GSQ; keys 1/2/3, T, D)

The Golem firmware is a separate program under GPL-3.0; its source and
kernels are at {firmware}.

golem-next is MIT licensed (LICENSE). Check the files with SHA256SUMS.
"""


def assemble(assembler: str, path: str, source: Path, output: Path) -> None:
    if assembler == "sjasmplus":
        command = [path, "--zxnext", "--nologo", "--msg=war", f"--raw={output}", source.name]
    else:
        command = [path, "-next", source.name, str(output)]
    subprocess.run(command, cwd=source.parent, check=True)
    if not output.is_file():
        sys.exit(f"{source.name}: no output")


def build(assembler: str, path: str, tree: Path, out: Path) -> None:
    shutil.copytree(REPO / "src", tree / "src")
    shutil.copytree(REPO / "include", tree / "include")
    (tree / "build").mkdir()
    if assembler == "sjasmplus":    # SNasm needs the directive, sjasmplus rejects it
        for source in (tree / "src").rglob("*.s"):
            text = source.read_text()
            source.write_text(re.sub(r"(?m)^(\s*)opt zxnext", r"\1; opt zxnext", text))

    driver = tree / "src" / "driver"
    assemble(assembler, path, driver / "mt32drv.s", tree / "build" / "mt32drv.bin")
    assemble(assembler, path, driver / "mt32_drv.s", out / "nextzxos" / "GOLEM.DRV")
    for name in DOTS:
        assemble(assembler, path, tree / "src" / "dot" / f"{name.lower()}.s", out / "dot" / name)
    # MT32ED.NEX: sjasmplus's SAVENEX writes it next to its source
    editor = tree / "src" / "apps" / "mt32ed"
    if assembler == "sjasmplus":
        subprocess.run([path, "--zxnext", "--nologo", "--msg=war", "main.s"], cwd=editor, check=True)
        (out / "apps").mkdir(exist_ok=True)
        shutil.copyfile(editor / "MT32ED.NEX", out / "apps" / "MT32ED.NEX")
    else:
        sys.exit("MT32ED.NEX needs sjasmplus (SAVENEX): build the package with --assembler sjasmplus")
    for slot in SLOTS:
        assemble(assembler, path, tree / "src" / "lib" / f"gseq_{slot.lower()}.s",
                 out / "lib" / f"GSEQ{slot}.BIN")
        assemble(assembler, path, tree / "src" / "lib" / f"gparam_{slot.lower()}.s",
                 out / "lib" / f"GPAR{slot}.BIN")


def check(out: Path) -> None:
    driver = (out / "nextzxos" / "GOLEM.DRV").read_bytes()
    # 8-byte header, 512-byte resident image, 2 bytes per relocation entry.
    if driver[:4] != b"NDRV" or len(driver) != 8 + 512 + 2 * driver[5]:
        sys.exit(f"GOLEM.DRV: {len(driver)} bytes, signature {driver[:4]!r}")
    for name in DOTS:
        size = (out / "dot" / name).stat().st_size
        # .GOLEM and its aliases: 8K that NextZXOS loads, then the overlay the
        # dot reads itself into its work bank ($6400 up to the 1K stack)
        limit = 8192 + 0x7BF0 - 0x6400 if name in GOLEM_DOTS else 8192
        if not 0 < size <= limit:
            sys.exit(f"{name}: {size} bytes")
    nex = (out / "apps" / "MT32ED.NEX").read_bytes()
    if nex[:4] != b"Next" or not 16384 < len(nex) < 65536:
        sys.exit(f"MT32ED.NEX: {len(nex)} bytes, signature {nex[:4]!r}")
    for slot in SLOTS:
        data = (out / "lib" / f"GSEQ{slot}.BIN").read_bytes()
        if not 0 < len(data) <= 8192 or data[27:32] != b"GSEQ\x01":
            sys.exit(f"GSEQ{slot}.BIN: bad size or signature")
        data = (out / "lib" / f"GPAR{slot}.BIN").read_bytes()
        if not 0 < len(data) <= 8192 or data[27:32] != b"GPAR\x01":
            sys.exit(f"GPAR{slot}.BIN: bad size or signature")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--assembler", choices=("sjasmplus", "snasm"), default="sjasmplus")
    parser.add_argument("--assembler-path", help="assembler executable (default: its name)")
    parser.add_argument("--version", default="1.0.0")
    parser.add_argument("--firmware", default="https://github.com/malandante/mt32-pi/releases",
                        help="where the Golem firmware and its source are published")
    parser.add_argument("--out", type=Path, default=REPO / "dist")
    args = parser.parse_args()
    args.out = args.out.resolve()
    path = args.assembler_path or ("SNasm" if args.assembler == "snasm" else "sjasmplus")

    name = f"golem-next-{args.version}"
    package = args.out / name
    if package.exists():
        shutil.rmtree(package)
    for folder in ("nextzxos", "dot", "lib", "tools", "docs", "midi"):
        (package / folder).mkdir(parents=True)
    with tempfile.TemporaryDirectory() as tmp:
        build(args.assembler, path, Path(tmp), package)
    check(package)
    for target, source in {**DOCS, **LIB_SOURCES}.items():
        (package / target).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(REPO / source, package / target)
    sys.path.insert(0, str(REPO / "tools" / "host"))
    import gseq  # the interactive demonstration, ready to play with .gsq
    demo, _ = gseq.convert((REPO / "src/midi/INTERACT.MID").read_bytes(), False, target="gm")
    (package / "midi" / "INTERACT.GSQ").write_bytes(demo)
    title = f"golem-next {args.version}"
    readme = README.format(version=args.version, rule="=" * len(title), firmware=args.firmware)
    (package / "README.txt").write_text(readme.replace("\n", "\r\n"), newline="")

    files = sorted(p for p in package.rglob("*") if p.is_file())
    sums = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(package).as_posix()}\n"
                   for p in files)
    (package / "SHA256SUMS").write_text(sums, newline="\n")
    files.append(package / "SHA256SUMS")

    archive = args.out / f"{name}.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as zf:
        for p in sorted(files):
            info = zipfile.ZipInfo(f"{name}/{p.relative_to(package).as_posix()}", ZIP_DATE)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            zf.writestr(info, p.read_bytes())
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    print(sums, end="")
    print(f"{digest}  {archive.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
