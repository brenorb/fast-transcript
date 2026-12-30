import itertools
import json
from datetime import datetime
from pathlib import Path
import unittest

from bench_insertions import alignment, compare, verify
from bench_lanes import errors
from score import word_edits


class FileModelMeasurements(unittest.TestCase):
    def test_portuguese_review_coverage(self):
        from bench_file_models import HASHES
        from bench_lanes import words

        suite = Path(__file__).resolve().parents[1] / "experiments/transcription_benchmarks"
        review = json.loads((suite / "references/5min-human.json").read_text())
        case = json.loads((suite / "datasets/unified-v2/pt-5min.json").read_text())
        self.assertEqual(review["audio_sha256"], HASHES["pt-5min"])
        self.assertNotEqual(review["audio_sha256"], HASHES["cozinha-de-pedra"])
        self.assertTrue(review["complete"])
        sections = review["confirmed_parts"]
        self.assertEqual(len(sections), review["total_parts"])
        self.assertEqual(sections[-1]["end"], review["audio_seconds"])
        self.assertEqual(review["audio_seconds"], case["audio_seconds"])
        reference = words(review["text"])
        self.assertEqual(words(" ".join(s["text"] for s in sections)), reference)
        self.assertEqual(words(" ".join(u["text"] for u in case["utterances"])), reference)
        self.assertEqual(len(reference), case["reference_words"])

    def test_instant_webgpu_comparison(self):
        from bench_file_models import HASHES

        for file, expected in [
            ("instant-stt-m1.jsonl", {
                ("ted", "GigaAM v4 INT4"), ("pt-5min", "TinyASR"), ("cozinha-de-pedra", "TinyASR"),
            }),
            ("instant-controls-m1.jsonl", {
                ("ted", "whisper-base.en"), ("ted", "tinyasr-en"),
                ("pt-5min", "tinyasr-pt"), ("cozinha-de-pedra", "tinyasr-pt"),
            }),
        ]:
            path = Path(__file__).with_name(file)
            rows = [json.loads(line) for line in path.read_text().splitlines()]
            self.assertEqual(len(rows), len(expected) * 3)
            for key in expected:
                group = [r for r in rows if (r["case"], r["model"]) == key]
                self.assertEqual([r["trial"] for r in group], [1, 2, 3])
                self.assertEqual(len({r["text_sha256"] for r in group}), 1)
            for row in rows:
                self.assertEqual(row["audio_sha256"], HASHES[row["case"]])
                self.assertEqual(row["power"], "AC Power")
                self.assertAlmostEqual(row["rtfx"], row["audio_s"] / row["wall_s"])
                self.assertRegex(row["commit"], r"^[0-9a-f]{40}$")
                self.assertIsNotNone(datetime.fromisoformat(row["started_utc"]).tzinfo)
                if file == "instant-stt-m1.jsonl":
                    self.assertEqual(row["engine"], "WebGPU")
                    self.assertLessEqual(row["first_s"], row["wall_s"])
                    self.assertLessEqual(row["display_model_s"], row["wall_s"])
                    self.assertGreater(row["last_stamp_s"], row["audio_s"] - 30)
                else:
                    self.assertFalse(row["stream"])
                    self.assertAlmostEqual(row["last_chunk_s"], row["audio_s"])
                if row["case"] == "cozinha-de-pedra":
                    self.assertNotIn("wer", row)
                else:
                    self.assertEqual(row["reference_words"], 3106 if row["case"] == "ted" else 988)
                    self.assertEqual(row["errors"], sum(row[k] for k in ("insertions", "deletions", "substitutions")))
                    self.assertAlmostEqual(row["wer"], row["errors"] / row["reference_words"])

    def test_bundled_file_engines(self):
        from bench_file_models import CASES, HASHES

        path = Path(__file__).with_name("file-models-m1-extended.jsonl")
        rows = [json.loads(line) for line in path.read_text().splitlines()]
        self.assertEqual(len(rows), 24)
        for key in ("commit", "checkout", "runner_sha256", "cli_sha256"):
            self.assertEqual(len({row[key] for row in rows}), 1)
        for case in CASES:
            group = [r for r in rows if (r["case"], r["model"], r["stream"]) == case]
            self.assertEqual([r["trial"] for r in group], [1, 2, 3])
            for key in ("text_sha256", "segments_sha256"):
                self.assertEqual(len({r[key] for r in group}), 1)
        for r in rows:
            self.assertEqual(r["audio_sha256"], HASHES[r["case"]])
            self.assertRegex(r["commit"], r"^[0-9a-f]{40}$")
            self.assertIsNotNone(datetime.fromisoformat(r["started_utc"]).tzinfo)
            self.assertAlmostEqual(r["audio_s"], r["last_chunk_s"], delta=1 / 16000)
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            if r["case"] == "cozinha-de-pedra":
                self.assertNotIn("wer", r)
                self.assertGreater(r["last_speech_s"], 1780)
            else:
                self.assertEqual(r["reference_words"], 3106 if r["case"] == "ted" else 988)
                self.assertEqual(r["errors"], r["substitutions"] + r["insertions"] + r["deletions"])
                self.assertAlmostEqual(r["wer"], r["errors"] / r["reference_words"])

    def test_stream_trials(self):
        path = Path(__file__).with_name("file-models-m1.jsonl")
        rows = [json.loads(line) for line in path.read_text().splitlines()]
        self.assertEqual(len(rows), 6)
        for key in ("commit", "audio_sha256", "audio_s", "reference_words"):
            self.assertEqual(len({row[key] for row in rows}), 1)
        for model in ("tinyasr-pt", "parakeet-v3-int8"):
            trials = [row for row in rows if row["model"] == model]
            self.assertEqual([row["trial"] for row in trials], [1, 2, 3])
            self.assertEqual(len({row["text_sha256"] for row in trials}), 1)
        for row in rows:
            self.assertTrue(row["stream"])
            self.assertRegex(row["commit"], r"^[0-9a-f]{40}$")
            self.assertIsNotNone(datetime.fromisoformat(row["started_utc"]).tzinfo)
            self.assertEqual(row["reference_words"], 988)
            self.assertEqual(row["errors"], row["substitutions"] + row["insertions"] + row["deletions"])
            self.assertAlmostEqual(row["errors"] / row["reference_words"], row["wer"], delta=1e-6)
            self.assertAlmostEqual(row["audio_s"] / row["wall_s"], row["rtfx"], delta=0.001)


class WordEdits(unittest.TestCase):
    def test_minimum_edits(self):
        sequences = [
            s for n in range(5) for s in itertools.product(("a", "b"), repeat=n)
        ]
        for ref, hyp in itertools.product(sequences, repeat=2):
            counts = word_edits(ref, hyp)
            ins, deleted, changed = (
                counts[key] for key in ("insertions", "deletions", "substitutions")
            )
            self.assertEqual(ins + deleted + changed, errors(ref, hyp))
            self.assertEqual(ins - deleted, len(hyp) - len(ref))
            self.assertGreaterEqual(min(ins, deleted, changed), 0)
            traced, matches, gaps = alignment(ref, hyp)
            self.assertEqual(traced, counts)
            self.assertEqual(sum(map(len, gaps.values())), ins)
            self.assertEqual(sum(matches), len(ref) - deleted - changed)

    def test_equal_cost_prefers_substitution(self):
        self.assertEqual(word_edits("ab", "ba")["substitutions"], 2)


class Insertions(unittest.TestCase):
    def test_both_orders_and_shared_gaps(self):
        for a, b, model in [("abxycd", "abcd", "q4"), ("abcd", "abxycd", "small.en")]:
            result = compare("abcd", a, b)
            self.assertEqual(
                result["selected"], [{"after_word": 2, "model": model, "words": 2}]
            )
        self.assertEqual(compare("abcd", "abxycd", "abxycd")["differing_gaps"], 0)
        self.assertEqual(compare("abcd", "abxycd", "abyxcd")["differing_gaps"], 1)
        self.assertEqual(alignment("ab", "aab")[2], {0: ["a"]})

    def test_requires_two_uninterrupted_matches_on_both_sides(self):
        for a, b in [
            ("axbcd", "abcd"),
            ("abcxd", "abcd"),
            ("abxcd", "abycd"),
            ("abxcd", "aybcd"),
            ("abxcyd", "abcd"),
            ("abxcd", "abcz"),
            ("abxcd", "bcd"),
        ]:
            self.assertEqual(compare("abcd", a, b)["selected"], [])

    def test_review_must_match_audio_and_selection(self):
        result = compare("abcd", "abxcd", "abcd")
        row = dict(**result["selected"][0], start_s=0, end_s=1, finding="restart")
        review = dict(result, selected=[row])
        verify(result, review, 1)
        for change in (
            {"end_s": 2},
            {"finding": "bad"},
            {"words": 2},
            {"after_word": 1},
        ):
            with self.assertRaises(ValueError):
                verify(result, dict(review, selected=[dict(row, **change)]), 1)
        with self.assertRaises(ValueError):
            verify(dict(result, audio_sha256="other"), review, 1)


if __name__ == "__main__":
    unittest.main()
