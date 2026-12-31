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

    def test_dedicated_browser_tree(self):
        previous = {(r["audio_sha256"], r["text_sha256"]): r for r in rows("instant-stt-m1.jsonl")}
        report = json.loads((ROOT / "lecture-m1.json").read_text())
        lecture = next(r for r in report["results"] if r["engine"] == "instant-stt")
        data = rows("instant-memory-m1.jsonl")
        self.assertCountEqual([(r["case"], r["trial"]) for r in data],
                              [(c, i) for c in ("ted", "pt-5min", "cozinha-de-pedra") for i in (1, 2, 3)])
        for r in data:
            control = previous[r["audio_sha256"], r["text_sha256"]]
            for key in ("commit", "archive_sha256", "case", "model", "engine", "audio_s"):
                self.assertEqual(r[key], control[key])
            self.assertEqual(r["power"], r["power_end"])
            self.assertGreater(r["peak_processes"], 1)
            self.assertGreater(r["samples"], 100)
            self.assertGreater(r["tree_peak_bytes"], r["baseline_bytes"])
            self.assertGreater(r["baseline_bytes"], 0)
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            if r["case"] == "cozinha-de-pedra":
                self.assertEqual(r["text_sha256"], lecture["text_sha256"])
                self.assertEqual(r["estimated_wer"], lecture["estimated_wer"])
                self.assertEqual(r["reference_text_sha256"], report["reference_text_sha256"])
            else:
                self.assertEqual(r["wer"], control["wer"])

    def test_single_run_controls(self):
        data = rows("lecture-memory-controls-m1.jsonl")
        report = json.loads((ROOT / "lecture-m1.json").read_text())
        by_engine = {r["engine"]: r for r in report["results"]}
        previous = rows("file-models-m1-extended.jsonl") + rows("file-models-m1.jsonl")
        expected = {
            "cozinha-de-pedra": ("tinyasr-stream", "tinyasr-continuous", "onnx"),
            "pt-5min": ("tinyasr-batch", "tinyasr-stream", "onnx-stream"),
            "ted": ("tinyasr-batch", "tinyasr-stream"),
        }
        self.assertCountEqual([(r["case"], r["variant"]) for r in data],
                              [(c, v) for c, variants in expected.items() for v in variants])
        for r in data:
            self.assertEqual(r["power"], r["power_end"])
            self.assertEqual(len(r["commit"]), 40)
            self.assertGreater(r["tree_peak_bytes"], 0)
            self.assertGreater(r["samples"], 100)
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            if r["case"] == "cozinha-de-pedra":
                ctrl = by_engine[r["variant"]]
                self.assertEqual(r["audio_sha256"], report["audio_sha256"])
                self.assertEqual(r["reference_text_sha256"], report["reference_text_sha256"])
                self.assertEqual(r["text_sha256"], ctrl["text_sha256"])
                self.assertEqual(r["estimated_wer"], ctrl["estimated_wer"])
                self.assertEqual(r["errors"], ctrl["errors"])
            else:
                ctrl = next(c for c in previous if c["case"] == r["case"]
                            and c["audio_sha256"] == r["audio_sha256"]
                            and c["text_sha256"] == r["text_sha256"]
                            and c["stream"] == r["variant"].endswith("-stream"))
                self.assertEqual(r["errors"], ctrl["errors"])
                self.assertEqual(r["reference_words"], ctrl["reference_words"])
                self.assertAlmostEqual(r["wer"], r["errors"] / r["reference_words"], places=5)
