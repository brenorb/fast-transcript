"""Validate recorded A/B results without requiring the models or the GPU."""

import json
import unittest
from pathlib import Path


def rows(filename):
    return [
        json.loads(line)
        for line in Path(__file__).with_name(filename).read_text().splitlines()
    ]


class UltraMemoryResults(unittest.TestCase):
    def test_paired_recordings(self):
        runs = rows("ultra-memory.jsonl")
        self.assertEqual(len(runs), 67)
        inputs = {r["audio_sha256"] for r in runs}
        self.assertEqual(len(inputs), 5)
        for audio in inputs:
            sample = [r for r in runs if r["audio_sha256"] == audio]
            expected = {"baseline", "fp16", "q4"}
            if sample[0].get("case", "").startswith("en-"):
                expected.update({"whisper-base.en", "whisper-small.en"})
            for k in expected:
                trials = [r for r in sample if r["variant"] == k]
                count = 5 if sample[0].get("case") == "en-ted-ken-robinson" else 3
                self.assertEqual(
                    sorted(r["trial"] for r in trials), list(range(1, count + 1))
                )
                for r in trials:
                    self.assertGreater(r["tree_peak_bytes"], 0)
                    self.assertGreater(r["process_peak_bytes"], 0)
                    self.assertGreater(r["samples"], 0)
                    self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
                    if r.get("case"):
                        self.assertAlmostEqual(
                            r["wer"], r["errors"] / r["reference_words"]
                        )
                    else:
                        self.assertNotIn("wer", r)
            original = [r for r in sample if r["variant"] in ("baseline", "fp16")]
            for field in ("text_sha256", "segments_sha256", "steps", "joint_calls"):
                self.assertEqual(len({r[field] for r in original}), 1, field)

    def test_resident_traces_and_allocation_probes(self):
        warm = rows("ultra-memory-warm.jsonl")
        self.assertEqual(len(warm), 54)
        for case in ("en-ted-ken-robinson", "pt-5min"):
            sample = [r for r in warm if r["case"] == case]
            self.assertEqual(len(sample), 27)
            self.assertEqual(
                len({r["trace_sha256"] for r in sample if r["variant"] != "q4"}), 1
            )
        runs = rows("ultra-memory.jsonl")
        for probe in rows("ultra-allocations.jsonl"):
            self.assertGreater(probe["metal"], 0)
            self.assertIn(
                probe["text_sha256"],
                {r["text_sha256"] for r in runs if r["variant"] == probe["variant"]},
            )


if __name__ == "__main__":
    unittest.main()
