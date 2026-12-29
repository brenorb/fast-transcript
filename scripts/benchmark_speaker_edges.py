#!/usr/bin/env python3
"""Shadow a conservative label repair on public meeting-pipeline benchmark outputs."""
from __future__ import annotations

import argparse
import array
from copy import deepcopy
import json
from pathlib import Path
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from scripts.benchmark_meeting_pipeline import RATE, require_speaker_cache, score
from scripts.test_live_speakers import run


def edge_candidate(cue, turns):
    """Reject competing voices, long silences, large boundary errors and weak evidence."""
    start, end = cue["start_s"], cue["end_s"]
    regions = sorted((max(start, t["start_s"]), min(end, t["end_s"]), t["speaker"])
                     for t in turns if t["start_s"] < end and t["end_s"] > start)
    if end <= start or len({r[2] for r in regions}) != 1 or regions[0][0] - start > .25:
        return None
    through = start
    covered = 0.
    for a, b, _ in regions:
        if a - through > 1.8:
            return None
        covered += max(0., b - max(through, a))
        through = max(through, b)
    if end - through > .75 or covered < .6 * (end - start):
        return None
    return regions[0][2]


def shadow(document, turns):
    projected = deepcopy(document["conversation"])
    sources = {}
    for record in document["timeline"]["records"]:
        for cue in record["cues"]:
            sources.setdefault((cue["start_s"], cue["end_s"]), set()).add(record["source_id"])
    # Cluster numbers are arbitrary across worker runs. Match them only through
    # unambiguous existing labels. No reference text is available at this step.
    labels = {}
    candidates = []
    for cue in projected["segments"]:
        if sources.get((cue["start_s"], cue["end_s"])) != {"system"}:
            continue
        voice = edge_candidate(cue, turns)
        if voice is None:
            continue
        if cue.get("speaker") is not None:
            labels.setdefault(voice, set()).add(cue["speaker"])
        else:
            candidates.append((cue, voice))
    for cue, voice in candidates:
        if len(labels.get(voice, ())) == 1:
            label, = labels[voice]
            if sum(label in values for values in labels.values()) == 1:
                cue["speaker"] = label
    return projected


def compare(directory, binary, models):
    session, = (directory / "sessions").glob("*/transcript.json")
    document = json.loads(session.read_text())
    pcm = array.array("h", session.with_name("system.pcm").read_bytes())
    if sys.byteorder != "little":
        pcm.byteswap()
    reply = run(binary, models, [x / 32768. for x in pcm], RATE, require_two_by_20s=False)
    final = reply["final"]
    if not final.get("refined") or final["replace_from_s"] != 0:
        raise ValueError("Need a complete refined speaker timeline")
    projected = shadow(document, final["turns"])
    reference = json.loads((directory / "reference.json").read_text())
    return dict(case=reference["case"], baseline=score(reference, document),
                candidate=score(reference, projected))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--model-dir", type=Path, required=True)
    parser.add_argument("--benchmark", type=Path, required=True)
    args = parser.parse_args()
    report = json.loads((args.benchmark / "report.json").read_text())
    if not report["complete"]:
        parser.error("Run the complete meeting-pipeline benchmark first")
    require_speaker_cache(args.model_dir)
    for row in report["runs"]:
        folder = args.benchmark / f"{row['case']}-{row['repetition']}"
        print(json.dumps(compare(folder, args.binary.resolve(), args.model_dir.resolve())), flush=True)
