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
