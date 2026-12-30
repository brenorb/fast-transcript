import itertools
import unittest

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

    def test_equal_cost_prefers_substitution(self):
        self.assertEqual(word_edits("ab", "ba")["substitutions"], 2)


if __name__ == "__main__":
    unittest.main()
