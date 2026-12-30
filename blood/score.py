"""Count normalized word edits against a reference, with linear working memory."""

import argparse
import hashlib
import json
import sys
from pathlib import Path

from bench_lanes import words


def word_edits(reference, hypothesis, *, trace=None):
    """Break ties in favor of a diagonal move, then deletion, then insertion."""
    cost = list(range(len(hypothesis) + 1))
    # The optional offline audit stores one byte per cell for backtracking.
    if trace is not None:
        trace.append(b"I" * len(cost))
    changes = [0] * len(cost)
    for i, a in enumerate(reference, 1):
        row, subs = [i], [0]
        if trace is not None:
            directions = bytearray(b"D")
        for j, b in enumerate(hypothesis, 1):
            diagonal = cost[j - 1] + (a != b)
            delete = cost[j] + 1
            add = row[-1] + 1
            best = min(diagonal, delete, add)
            row.append(best)
            if diagonal == best:
                subs.append(changes[j - 1] + (a != b))
            elif delete == best:
                subs.append(changes[j])
            else:
                subs.append(subs[-1])
            if trace is not None:
                directions.extend(
                    b"M" if diagonal == best else b"D" if delete == best else b"I"
                )
        if trace is not None:
            trace.append(directions)
        cost, changes = row, subs
    # Insertions minus deletions equals the difference in word counts.
    delta = len(hypothesis) - len(reference)
    insertions = (cost[-1] - changes[-1] + delta) // 2
    return {
        "errors": cost[-1],
        "substitutions": changes[-1],
        "insertions": insertions,
        "deletions": insertions - delta,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    args = parser.parse_args()
    case = json.loads(args.manifest.read_text())
    text = json.load(sys.stdin)["text"]
    ref = words(" ".join(u["text"] for u in case["utterances"]))
    hyp = words(text)
    assert len(ref) == case["reference_words"] and ref
    counts = word_edits(ref, hyp)
    rate = counts["errors"] / len(ref)
    metric = {"wer": rate}
    if case.get("reference_type") == "mixed-human-estimated":
        text = " ".join(u["text"] for u in case["utterances"])
        if hashlib.sha256(text.encode()).hexdigest() != case["text_sha256"]:
            raise ValueError("reference text checksum mismatch")
        metric = dict(estimated_wer=rate, reference_type=case["reference_type"],
                      reference_text_sha256=case["text_sha256"])
    print(
        json.dumps(
            {
                "case": case["case"],
                "text_sha256": hashlib.sha256(text.encode()).hexdigest(),
                "reference_words": len(ref),
                "words": len(hyp),
                **counts,
                **metric,
            }
        )
    )
