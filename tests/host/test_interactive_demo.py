import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools" / "host"))
import gseq  # noqa: E402


class InteractiveDemoTest(unittest.TestCase):
    def test_committed_file_matches_generator(self):
        with tempfile.TemporaryDirectory() as out:
            subprocess.run([sys.executable, str(REPO / "tools/host/make_interactive_demo.py"), out],
                           check=True, capture_output=True)
            self.assertEqual((Path(out) / "INTERACT.MID").read_bytes(),
                             (REPO / "src/midi/INTERACT.MID").read_bytes())

    def test_converts_with_the_labels_and_hooks_the_keys_expect(self):
        data, sequence = gseq.convert((REPO / "src/midi/INTERACT.MID").read_bytes(), False, target="gm")
        decoded = gseq.decode(data)
        self.assertEqual(sequence.labels, ["calm", "bridge", "fight", "outro"])
        self.assertEqual(sorted({j["hook"] for j in decoded.jumps}), [0, 1, 2])
        layers = [p for _, kind, p in decoded.records if kind == "control:22"]
        self.assertIn(bytes([3, 9, 1]), layers)          # hook 3 brings the drums
        self.assertLessEqual(len(data), 8192)            # one bank


if __name__ == "__main__":
    unittest.main()
