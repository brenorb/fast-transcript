"""Locate isolated insertions in two transcripts without exporting any speech."""

import argparse
import hashlib
import json
import wave
from pathlib import Path

from bench_lanes import words
from score import word_edits


def alignment(ref, hyp):
    trace = []
    counts = word_edits(ref, hyp, trace=trace)
    matches = [False] * len(ref)
    gaps = {}
    i, j = len(ref), len(hyp)
    while i or j:
        move = trace[i][j]
        if move == ord("I"):
            j -= 1
            gaps.setdefault(i, []).append(hyp[j])
        elif move == ord("D"):
            i -= 1
        else:
            i -= 1
            j -= 1
            matches[i] = ref[i] == hyp[j]
    return counts, matches, gaps


def compare(ref, q4, small):
    left, a, x = alignment(ref, q4)
    right, b, y = alignment(ref, small)
    differing = sorted(i for i in x.keys() | y.keys() if x.get(i) != y.get(i))
    selected = []
    for i in differing:
        if i in x and i in y:
            continue
        if i < 2 or i + 2 > len(ref):
            continue
        if not all(a[j] and b[j] for j in range(i - 2, i + 2)):
            continue
        if any(j in x or j in y for j in (i - 1, i + 1)):
            continue
        selected.append(
            {
                "after_word": i,
                "model": "q4" if i in x else "small.en",
                "words": len(x.get(i) or y[i]),
            }
        )
    return {
        "q4": left,
        "small_en": right,
        "differing_gaps": len(differing),
        "selected": selected,
    }


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


def verify(result, review, seconds):
    rows = review["selected"]
    for row in rows:
        if not 0 <= row["start_s"] < row["end_s"] <= seconds:
            raise ValueError("clip outside audio")
        if row["finding"] not in {
            "restart",
            "discourse",
            "hesitation",
            "event",
            "uncertain",
            "unsupported",
        }:
            raise ValueError("unknown finding")
    stripped = [{k: r[k] for k in ("after_word", "model", "words")} for r in rows]
    if result != {**review, "selected": stripped}:
        raise ValueError("review belongs to a different input, transcript or alignment")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("manifest", "wav", "q4", "small_en"):
        parser.add_argument(key, type=Path)
    parser.add_argument("--review", type=Path)
    args = parser.parse_args()
    case = json.loads(args.manifest.read_text())
    ref = words(" ".join(u["text"] for u in case["utterances"]))
    if not ref or len(ref) != case["reference_words"]:
        raise ValueError("unexpected reference word count")
    with wave.open(str(args.wav)) as f:
        seconds = f.getnframes() / f.getframerate()
    with args.wav.open("rb") as f:
        sha = hashlib.sha256()
        for data in iter(lambda: f.read(1024 * 1024), b""):
            sha.update(data)
    q4, small = [json.loads(p.read_text())["text"] for p in (args.q4, args.small_en)]
    result = dict(
        case=case["case"],
        audio_sha256=sha.hexdigest(),
        reference_sha256=digest(" ".join(ref)),
        reference_words=len(ref),
        q4_sha256=digest(q4),
        small_en_sha256=digest(small),
        **compare(ref, words(q4), words(small)),
    )
    if args.review:
        verify(result, json.loads(args.review.read_text()), seconds)
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
