"""GSEQ 1.1 interactive records from the converter (docs/m6-interactive.md)."""
from __future__ import annotations

import json
import struct
import sys
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / "tools" / "host"
sys.path.insert(0, str(TOOLS))

import gseq  # noqa: E402
from gseq import GseqError, convert, decode, wire_bytes  # noqa: E402


def vlq(value: int) -> bytes:
    return gseq.encode_vlq(value)


def smf(track: bytes, division: int = 96) -> bytes:
    """One track at 120 bpm by default: 96 ticks = 500 ms."""
    return (b"MThd" + struct.pack(">IHHH", 6, 0, 1, division)
            + b"MTrk" + struct.pack(">I", len(track)) + track)


def text(kind: int, value: str) -> bytes:
    body = value.encode()
    return bytes([0xFF, kind]) + vlq(len(body)) + body


def marker(value: str) -> bytes:
    return text(0x06, value)


END = vlq(0) + b"\xFF\x2F\x00"


def song() -> bytes:
    """explore (0-1000 ms) with a held chord into the jump; fight (1000-2000)."""
    return smf(
        vlq(0) + marker("label:explore")
        + vlq(0) + b"\xC1\x05"
        + vlq(0) + b"\x91\x3C\x64"          # held across the jump: ends at 1250 ms
        + vlq(48) + b"\x91\x40\x64"         # 250 ms, ends at 1000 ms (same ms as the jump)
        + vlq(144) + b"\x81\x40\x00"        # 1000 ms
        + vlq(0) + marker("jump:1:fight")
        + vlq(0) + marker("jump:0:explore")
        + vlq(0) + marker("label:fight")
        + vlq(0) + b"\x91\x43\x64"          # first note of fight, after the label
        + vlq(48) + b"\x81\x3C\x00"         # 1250 ms: the held note
        + vlq(0) + marker("mark:5")
        + vlq(0) + marker("layer:2:10:on")
        + vlq(0) + text(0x01, "volume:3:6:0:2000")
        + vlq(144) + b"\x81\x43\x00"        # 2000 ms
        + vlq(0) + marker("jump:0:fight")
        + END)


class InteractiveTests(unittest.TestCase):
    def test_header_marks_version_1_1_with_hooks(self) -> None:
        out, _ = convert(song(), False)
        major, minor, _, flags, _ = struct.unpack("<BBHHH", out[4:12])
        self.assertEqual((major, minor), (1, 1))
        self.assertTrue(flags & gseq.FLAG_HOOKS)

    def test_labels_and_jumps_resolve(self) -> None:
        out, sequence = convert(song(), False)
        decoded = decode(out)
        self.assertEqual(sequence.labels, ["explore", "fight"])
        self.assertEqual([ms for _, ms in decoded.labels], [0, 1000])
        self.assertEqual(decoded.records[0][1], "control:04")      # label table first
        jumps = [(j["ms"], j["hook"], j["to_ms"]) for j in decoded.jumps]
        self.assertEqual(jumps, [(1000, 1, 1000), (1000, 0, 0), (2000, 0, 1000)])
        offsets = {offset for offset, _ in decoded.labels}
        self.assertTrue(all(j["offset"] in offsets for j in decoded.jumps))

    def test_notes_left_sounding_are_precalculated(self) -> None:
        decoded = decode(convert(song(), False)[0])
        first = decoded.jumps[0]
        # 3C on channel 2 is held until 1250 ms; 40 ends at 1000 ms, before the hooks
        self.assertEqual(first["notes"], [(1, 0x3C, 250)])
        self.assertEqual(decoded.jumps[2]["notes"], [])

    def test_same_millisecond_order(self) -> None:
        decoded = decode(convert(song(), False)[0])
        at_1000 = [(kind, payload) for ms, kind, payload in decoded.records if ms == 1000]
        kinds = [kind if kind != "midi" else payload[:2].hex() for kind, payload in at_1000]
        self.assertEqual(kinds, ["8140", "control:20", "control:20", "control:03", "9143"])

    def test_layers_at_a_label_run_after_a_jump_there(self) -> None:
        track = (vlq(0) + marker("layer:0:10:on") + vlq(0) + marker("label:a") + vlq(0) + marker("mark:2")
                 + vlq(0) + b"\x99\x24\x64" + vlq(96) + b"\x89\x24\x00" + vlq(0) + marker("jump:0:a") + END)
        decoded = decode(convert(smf(track), False)[0])
        kinds = [kind for ms, kind, _ in decoded.records if ms == 0][1:]   # after the label table
        self.assertEqual(kinds, ["control:03", "control:22", "control:10", "midi"])

    def test_marks_layers_and_volume_records(self) -> None:
        decoded = decode(convert(song(), False)[0])
        found = {kind: params for _, kind, params in decoded.records if kind in
                 ("control:10", "control:22", "control:23")}
        self.assertEqual(found["control:10"], bytes([5]))
        self.assertEqual(found["control:22"], bytes([2, 9, 1]))
        self.assertEqual(found["control:23"], bytes([3, 5, 0]) + (2000).to_bytes(2, "little"))

    def test_linear_playback_is_unchanged(self) -> None:
        """A phase 1 library skips the new records: the same MIDI bytes come out."""
        plain = song()
        for directive in ("label:explore", "jump:1:fight", "jump:0:explore", "label:fight",
                          "mark:5", "layer:2:10:on", "jump:0:fight"):
            plain = plain.replace(marker(directive), marker("x" * len(directive)))
        plain = plain.replace(text(0x01, "volume:3:6:0:2000"), text(0x01, "x" * 17))
        with_hooks = decode(convert(song(), False)[0])
        without = decode(convert(plain, False)[0])
        self.assertEqual(sorted(wire_bytes(with_hooks)), sorted(wire_bytes(without)))
        self.assertEqual(len(wire_bytes(with_hooks)), len(wire_bytes(without)))

    def test_layer_on_channel_10_and_state_mismatch_warn(self) -> None:
        _, sequence = convert(song(), False)
        self.assertTrue(any("channel 10" in w for w in sequence.warnings))
        track = (vlq(0) + marker("label:a") + vlq(0) + b"\xC0\x01" + vlq(0) + b"\xB0\x07\x64"
                 + vlq(80) + b"\xC0\x02" + vlq(16) + marker("jump:1:a") + END)
        _, sequence = convert(smf(track), False)
        self.assertTrue(any("program is 2 here but 1 at the label" in w for w in sequence.warnings))
        self.assertFalse(any("cc7" in w for w in sequence.warnings))

    def test_errors(self) -> None:
        cases = {
            "undefined": vlq(0) + marker("jump:1:nowhere") + END,
            "twice": vlq(0) + marker("label:a") + vlq(0) + marker("label:a") + END,
            "bad name": vlq(0) + marker("label:a-b") + END,
            "bad hook": vlq(0) + marker("label:a") + vlq(0) + marker("jump:300:a") + END,
            "bad channel": vlq(0) + marker("layer:1:17:on") + END,
            "bad word": vlq(0) + marker("layer:1:2:maybe") + END,
            "bad mark": vlq(0) + marker("mark:0") + END,
        }
        for name, track in cases.items():
            with self.subTest(name), self.assertRaises(GseqError):
                convert(smf(track), False)
        notes = b"".join(vlq(0) + bytes([0x90, n, 0x64]) for n in range(33))
        offs = b"".join(vlq(0) + bytes([0x80, n, 0]) for n in range(33))
        track = vlq(0) + marker("label:a") + notes + vlq(10) + marker("jump:1:a") + vlq(10) + offs + END
        with self.assertRaises(GseqError):
            convert(smf(track), False)

    def test_other_text_events_are_ignored(self) -> None:
        track = vlq(0) + text(0x01, "Composed by someone") + vlq(0) + b"\x90\x3C\x64" + END
        out, _ = convert(smf(track), False)
        self.assertEqual(out[5], 0)   # still GSEQ 1.0

    def test_json_directives(self) -> None:
        document = {"messages": [
            {"ms": 0, "directive": "label:intro"},
            {"ms": 0, "bytes": "90 3c 64"},
            {"ms": 500, "bytes": "80 3c 00"},
            {"ms": 500, "directive": "jump:7:intro"}], "end_ms": 500}
        decoded = decode(convert(json.dumps(document).encode(), True)[0])
        self.assertEqual([(j["hook"], j["to_ms"]) for j in decoded.jumps], [(7, 0)])


if __name__ == "__main__":
    unittest.main()
