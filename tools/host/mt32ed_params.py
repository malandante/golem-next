#!/usr/bin/env python3
"""The MT-32's parameters for the MT-32 editor (docs/mt32-editor.md).

The single source of truth for what each byte of the MT-32's memory means:
its offset in its block, its range on the MT-32 and on the CM-32L/LAPC-I, how
it is shown (Roland's units, as on the MT-32's sheets) and its label. Ranges
as in Munt 2.7.0 (mt32emu/src/Structures.h); master tune as Munt hears it
(Synth.cpp: 440 Hz x 2^((v - 64) / 1536)).

    python3 tools/host/mt32ed_params.py src/apps/mt32ed/params.s

writes the tables the editor assembles; the tests import this module.
"""

from __future__ import annotations

import math
import sys
from dataclasses import dataclass

# How a value is shown (the editor's K_* constants, in this order)
KINDS = ["NUM", "ONE", "LIST", "NOTE", "BIAS", "PAN", "CHAN", "TUNE", "TIMBRE", "NAME", "MUTE", "STRUCT", "RTIMBRE"]


@dataclass
class Param:
    offset: int
    label: str
    max_mt: int
    kind: str = "NUM"
    arg: int = 0            # NUM: bias subtracted; LIST: list index
    max_cm: int | None = None   # CM-32L/LAPC-I, when it differs

    @property
    def maxcm(self):
        return self.max_mt if self.max_cm is None else self.max_cm


LISTS: dict[str, list[str]] = {
    "onoff": ["OFF", "ON"],
    "group": ["A", "B", "I", "R"],
    "assign": ["POLY1", "POLY2", "POLY3", "POLY4"],
    "revmode": ["ROOM", "HALL", "PLATE", "TAP DELAY"],
    "envmode": ["NORMAL", "NO SUSTAIN"],
    "wave": ["SQU", "SAW", "SQU/2", "SAW/2"],
    "keyf": ["-1", "-1/2", "-1/4", "0", "1/8", "1/4", "3/8", "1/2", "5/8", "3/4", "7/8", "1", "5/4", "3/2",
             "2", "s1", "s2"],
    "romset": ["OLD MT-32", "NEW MT-32", "CM-32L"],   # the Golem's setting 00 21
    "fileformat": [".SYX", ".MID"],                   # the files screen
    "include": ["THE SONG'S SET-UP", "EVERYTHING"],
}
LIST_IDS = {name: i for i, name in enumerate(LISTS)}


def L(name):
    return LIST_IDS[name]


# System, 10 00 00 (23 bytes)
SYSTEM = [
    Param(0x00, "Master tune", 127, "TUNE"),
    Param(0x01, "Reverb mode", 3, "LIST", L("revmode")),
    Param(0x02, "Reverb time", 7, "ONE"),
    Param(0x03, "Reverb level", 7, "NUM"),
] + [Param(0x04 + i, f"Reserve {i + 1 if i < 8 else 'R'}", 32) for i in range(9)] \
  + [Param(0x0D + i, f"Channel {i + 1 if i < 8 else 'R'}", 16, "CHAN") for i in range(9)] \
  + [Param(0x16, "Master volume", 100)]

# A part, 03 00 00 + part x 16 (the patch and the part's level and panning)
PART = [
    Param(0x00, "Group", 3, "LIST", L("group")),
    Param(0x01, "Timbre", 63, "TIMBRE"),
    Param(0x02, "Key shift", 48, "NUM", 24),
    Param(0x03, "Fine tune", 100, "NUM", 50),
    Param(0x04, "Bend range", 24),
    Param(0x05, "Assign", 3, "LIST", L("assign")),
    Param(0x06, "Reverb", 1, "LIST", L("onoff")),
    Param(0x08, "Level", 100),
    Param(0x09, "Pan", 14, "PAN"),
]

# A patch in patch memory, 05 00 00 + n x 8 (the first 7 bytes of a part)
PATCH = PART[:7]

# A rhythm key, 03 01 10 + (key - 24) x 4
RHYTHM = [
    Param(0x00, "Timbre", 94, "RTIMBRE", 0, 127),
    Param(0x01, "Level", 100),
    Param(0x02, "Pan", 14, "PAN"),
    Param(0x03, "Reverb", 1, "LIST", L("onoff")),
]

# A timbre's common part, 14 bytes
COMMON = [
    Param(0x00, "Name", 127, "NAME"),
    Param(0x0A, "Structure 1-2", 12, "STRUCT"),
    Param(0x0B, "Structure 3-4", 12, "STRUCT"),
    Param(0x0C, "Partial mute", 15, "MUTE"),
    Param(0x0D, "Env mode", 1, "LIST", L("envmode")),
]

# A partial, 58 bytes, at 0x0E + partial x 0x3A in the timbre
PARTIAL = [
    Param(0x00, "Pitch coarse", 96, "NOTE"),
    Param(0x01, "Pitch fine", 100, "NUM", 50),
    Param(0x02, "Pitch keyfollow", 16, "LIST", L("keyf")),
    Param(0x03, "Bender", 1, "LIST", L("onoff")),
    Param(0x04, "Waveform", 1, "LIST", L("wave"), 3),
    Param(0x05, "PCM wave", 127, "ONE"),
    Param(0x06, "Pulse width", 100),
    Param(0x07, "PW velo sens", 14, "NUM", 7),
    Param(0x08, "P-ENV depth", 10),
    Param(0x09, "P-ENV velo sens", 100),
    Param(0x0A, "P-ENV time keyf", 4),
] + [Param(0x0B + i, f"P-ENV time {i + 1}", 100) for i in range(4)] \
  + [Param(0x0F + i, f"P-ENV level {n}", 100, "NUM", 50) for i, n in enumerate(["0", "1", "2", "sust", "end"])] + [
    Param(0x14, "LFO rate", 100),
    Param(0x15, "LFO depth", 100),
    Param(0x16, "LFO mod sens", 100),
    Param(0x17, "TVF cutoff", 100),
    Param(0x18, "TVF resonance", 30),
    Param(0x19, "TVF keyfollow", 14, "LIST", L("keyf")),
    Param(0x1A, "TVF bias point", 127, "BIAS"),
    Param(0x1B, "TVF bias level", 14, "NUM", 7),
    Param(0x1C, "TVF env depth", 100),
    Param(0x1D, "TVF env velo", 100),
    Param(0x1E, "TVF depth keyf", 4),
    Param(0x1F, "TVF time keyf", 4),
] + [Param(0x20 + i, f"TVF time {i + 1}", 100) for i in range(5)] \
  + [Param(0x25 + i, f"TVF level {n}", 100) for i, n in enumerate(["1", "2", "3", "sust"])] + [
    Param(0x29, "TVA level", 100),
    Param(0x2A, "TVA velo sens", 100, "NUM", 50),
    Param(0x2B, "TVA bias point 1", 127, "BIAS"),
    Param(0x2C, "TVA bias level 1", 12, "NUM", 12),
    Param(0x2D, "TVA bias point 2", 127, "BIAS"),
    Param(0x2E, "TVA bias level 2", 12, "NUM", 12),
    Param(0x2F, "TVA time keyf", 4),
    Param(0x30, "TVA time velo", 4),
] + [Param(0x31 + i, f"TVA time {i + 1}", 100) for i in range(5)] \
  + [Param(0x36 + i, f"TVA level {n}", 100) for i, n in enumerate(["1", "2", "3", "sust"])]

BLOCKS = {"system": SYSTEM, "part": PART, "patch": PATCH, "rhythm": RHYTHM, "common": COMMON, "partial": PARTIAL}

# Partial structures 1-13 (Munt Part.cpp): which partial is PCM, and how the
# pair is mixed: 0 mixed, 1 ring modulation plus the first, 2 ring only,
# 3 the pair split left and right.
STRUCT_PCM = [0, 0, 2, 2, 1, 3, 3, 0, 3, 0, 2, 1, 3]
STRUCT_MIX = [0, 1, 0, 1, 1, 0, 1, 3, 3, 2, 2, 2, 2]
MIX_TEXT = ["+", "R+", "+", "R"]


def structure_text(n):
    """Short description of structure n (0-12): S synth, P PCM."""
    a = "P" if STRUCT_PCM[n] & 2 else "S"
    b = "P" if STRUCT_PCM[n] & 1 else "S"
    mix = STRUCT_MIX[n]
    op = {0: "+", 1: "R+", 2: "R", 3: "L/R"}[mix]
    return f"{n + 1:2d} {a}{op}{b}"


NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]


def show(p: Param, v: int) -> str:
    """The value as the editor shows it (Roland's units); the tests check the
    editor's text against this."""
    k = p.kind
    if k == "NUM":
        n = v - p.arg
        return f"{n:+d}" if p.arg else str(n)
    if k == "ONE":
        return str(v + 1)
    if k == "LIST":
        return LISTS[list(LISTS)[p.arg]][v]
    if k == "NOTE":
        return f"{NOTE_NAMES[v % 12]}{v // 12 + 1}"
    if k == "BIAS":
        n = 33 + (v & 63)       # A1 = MIDI 33
        return ("<" if v < 64 else ">") + f"{NOTE_NAMES[n % 12]}{n // 12 - 1}"
    if k == "PAN":
        return "R" + str(7 - v) if v < 7 else "L" + str(v - 7) if v > 7 else "0"
    if k == "CHAN":
        return "OFF" if v == 16 else str(v + 1)
    if k == "TUNE":
        return f"{tune_tenths(v) / 10:.1f}"
    if k == "STRUCT":
        return structure_text(v)
    if k == "MUTE":
        return "".join("1234"[i] if v & (1 << i) else "-" for i in range(4))
    if k == "RTIMBRE":
        return f"I{v + 1:02d}" if v < 64 else f"R{v - 63:02d}" if v < 94 or p.max_cm else "OFF"
    return str(v)


def tune_tenths(v):
    return round(4400 * 2 ** ((v - 64) / 1536))


def emit(out):
    w = out.write
    w("; Generated by tools/host/mt32ed_params.py: do not edit.\n")
    w("; The MT-32's parameters (docs/mt32-editor.md); ranges as in Munt 2.7.0.\n\n")
    for i, k in enumerate(KINDS):
        w(f"K_{k:<10} equ {i}\n")
    w("\n; Parameter: offset, max MT-32, max CM-32L, kind, argument, label\n")
    w("P_OFFSET equ 0\nP_MAX equ 1\nP_MAXCM equ 2\nP_KIND equ 3\nP_ARG equ 4\nP_LABEL equ 5\nP_SIZE equ 7\n\n")
    for name, params in BLOCKS.items():
        w(f"PT_{name.upper()}_COUNT equ {len(params)}\n")
        w(f"pt_{name}:\n")
        for i, p in enumerate(params):
            w(f"        db ${p.offset:02X},{p.max_mt},{p.maxcm},K_{p.kind},{p.arg}\n")
            w(f"        dw pl_{name}_{i}\n")
        w("\n")
    for name, params in BLOCKS.items():
        for i, p in enumerate(params):
            w(f"pl_{name}_{i}: db \"{p.label}\",0\n")
    w("\n; Lists: for each, the width, the number of entries, then the entries padded to the width\n")
    for i, name in enumerate(LISTS):
        w(f"LS_{name.upper()} equ {i}\n")
    w("ls_table:\n")
    for name in LISTS:
        w(f"        dw ls_{name}\n")
    for name, items in LISTS.items():
        width = max(len(s) for s in items)
        w(f"ls_{name}: db {width},{len(items)}\n")
        for s in items:
            w(f"        db \"{s.ljust(width)}\"\n")
    w("\n; Partial structures 1-13, 7 characters each\n")
    w("ls_struct:\n")
    for n in range(13):
        w(f"        db \"{structure_text(n).ljust(7)}\"\n")
    w("\n; Master tune: tenths of a hertz for each value, as Munt hears it\n")
    w("tune_tenths:\n")
    for i in range(0, 128, 8):
        w("        dw " + ",".join(str(tune_tenths(v)) for v in range(i, i + 8)) + "\n")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    with open(sys.argv[1], "w", newline="\n") as f:
        emit(f)
