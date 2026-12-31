import json
from pathlib import Path
import unittest

ROOT = Path(__file__).parent


def rows(name):
    return list(map(json.loads, (ROOT / name).read_text().splitlines()))


class MemoryMeasurements(unittest.TestCase):
    def test_three_rotations_and_lecture_identity(self):
        report = json.loads((ROOT / "lecture-m1.json").read_text())
        scores = {r["text_sha256"]: r for r in report["results"]}
        data = rows("lecture-memory-m1.jsonl")
        self.assertEqual(len(data), 9)
        for key in ("cli_sha256", "runner_sha256", "sampler_sha256", "power", "commit"):
            self.assertEqual(len({r[key] for r in data}), 1)
        for name in ("fp16", "compact", "tinyasr-batch"):
            group = [r for r in data if r["variant"] == name]
            self.assertEqual([r["trial"] for r in group], [1, 2, 3])
            self.assertEqual(sorted(r["order"] for r in group), [1, 2, 3])
        for r in data:
            score = scores[r["text_sha256"]]
            self.assertEqual(score["engine"], "q4" if r["variant"] == "compact" else r["variant"])
            self.assertEqual(r["audio_sha256"], report["audio_sha256"])
            self.assertEqual(r["reference_text_sha256"], report["reference_text_sha256"])
            self.assertEqual(r["estimated_wer"], score["estimated_wer"])
            self.assertEqual(r["last_chunk_s"], report["audio_seconds"])
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            self.assertGreater(r["tree_peak_bytes"], 0)
            self.assertGreater(r["samples"], 1000)
