import itertools
import unittest

from bench_insertions import alignment, compare, verify
from bench_lanes import errors
from score import word_edits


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
