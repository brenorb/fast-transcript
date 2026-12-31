import hashlib
import json
from pathlib import Path
import unittest

from bench_file_models import HASHES
from bench_lanes import words

ROOT = Path(__file__).resolve().parents[1]
REFS = ROOT / "experiments/transcription_benchmarks/references"


class LectureReference(unittest.TestCase):
    def test_review_boundary_and_coverage(self):
        ref = json.loads((REFS / "cozinha-de-pedra-v1.json").read_text())
        human = json.loads((REFS / "5min-human.json").read_text())
        self.assertEqual(ref["audio_sha256"], HASHES["cozinha-de-pedra"])
        self.assertEqual(ref["audio_seconds"], 1787.58825)
        self.assertEqual(ref["reference_type"], "mixed-human-estimated")
        self.assertFalse(ref["human_review_complete"])
        parts = ref["utterances"]
        boundary = human["total_parts"]
        for p, original in zip(parts[:boundary], human["confirmed_parts"], strict=True):
            self.assertEqual(p, dict(start_s=original["start"], end_s=original["end"],
                                     text=original["text"], source="human"))
        self.assertEqual(ref["human_prefix_words"], len(words(human["text"])))
        self.assertEqual(ref["human_prefix_seconds"], human["audio_seconds"])
        self.assertEqual(parts[boundary]["start_s"], human["audio_seconds"])
        self.assertTrue(all(p["source"] == "estimated" for p in parts[boundary:]))
        self.assertGreater(parts[-1]["end_s"], 1780)
        last = 0
        for p in parts:
            self.assertLessEqual(last, p["start_s"])
            self.assertLess(p["start_s"], p["end_s"])
            self.assertLessEqual(p["end_s"], ref["audio_seconds"])
            self.assertTrue(words(p["text"]))
            last = p["end_s"]
        text = " ".join(p["text"] for p in parts)
        self.assertTrue(text.startswith(human["text"] + " Há três anos"))
        self.assertEqual(hashlib.sha256(text.encode()).hexdigest(), ref["text_sha256"])
        self.assertEqual(len(words(text)), ref["reference_words"])
        self.assertEqual(ref["reference_words"], 5877)

    def test_score_provenance_and_distances(self):
        from bench_file_models import lecture_reference
        from statistics import median

        report = json.loads(Path(__file__).with_name("lecture-m1.json").read_text())
        ref, checksum = lecture_reference(HASHES["cozinha-de-pedra"], report["audio_seconds"])
        self.assertEqual(report["reference_text_sha256"], checksum)
        self.assertEqual(report["reference_words"], len(ref))
        self.assertEqual(report["audio_sha256"], HASHES["cozinha-de-pedra"])
        with self.assertRaises(ValueError):
            lecture_reference(HASHES["pt-5min"], report["audio_seconds"])
        engines = {r["engine"]: r for r in report["results"]}
        self.assertEqual(len(engines), 8)
        onnx = engines["onnx"]
        self.assertNotIn("timing", onnx)
        run = onnx["single_run"]
        self.assertEqual(run["lanes"], 4)
        self.assertGreaterEqual(run["wall_s"], run["load_s"] + run["transcribe_s"])
        self.assertAlmostEqual(run["rtfx"], report["audio_seconds"] / run["wall_s"])
        for name, row in engines.items():
            self.assertNotIn("wer", row)
            self.assertAlmostEqual(row["estimated_wer"], row["errors"] / len(ref))
            distances = row["pairwise_word_edits"]
            self.assertEqual(set(distances), set(engines))
            self.assertEqual(distances[name], 0)
            for other, distance in distances.items():
                self.assertEqual(distance, engines[other]["pairwise_word_edits"][name])
                self.assertLessEqual(abs(row["errors"] - engines[other]["errors"]), distance)
                self.assertLessEqual(distance, row["errors"] + engines[other]["errors"])
            if "timing" in row:
                timing = row["timing"]
                path = Path(__file__).parent / timing["file"]
                trials = [t for t in map(json.loads, path.read_text().splitlines())
                          if t["audio_sha256"] == report["audio_sha256"]
                          and t["text_sha256"] == row["text_sha256"]
                          and t.get("variant") == timing["variant"]
                          and t["commit"] == timing["commit"]]
                self.assertEqual(len(trials), timing["trials"])
                self.assertAlmostEqual(median(t["wall_s"] for t in trials), timing["median_s"])
