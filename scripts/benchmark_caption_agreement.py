#!/usr/bin/env python3
"""Compare local speech to original-language captions. No network or speaker labels."""
import argparse
import hashlib
import html
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
if not __package__:
    sys.path.insert(0, str(ROOT))
from scripts.benchmark_transcription_engines import edit_distance, normalize

DATA = ROOT / "experiments/transcription_benchmarks"


def caption_text(vtt):
    lines = []
    for block in re.split(r"\n\s*\n", vtt.strip()):
        rows = block.splitlines()
        time_row = next((i for i, row in enumerate(rows) if "-->" in row), None)
        if time_row is not None:
            lines.extend(html.unescape(re.sub(r"<[^>]*>", "", row)) for row in rows[time_row + 1:])
    return " ".join(lines)


def inputs(flow):
    folder = DATA / "datasets/unified-v2"
    ted = json.loads((folder / "en-ted-ken-robinson.json").read_text())
    if ted["language"] != "en" or len(ted["utterances"]) != 1:
        raise ValueError("Expected one English reference transcript")
    yield "TED", "publisher-edited English", folder / "audio/ted-full.wav", ted["utterances"][0]["text"]
    if flow:
        for row in json.loads((flow / "cases.json").read_text()):
            audio = flow / "clips" / (row["id"] + ".wav")
            if hashlib.sha256(audio.read_bytes()).hexdigest() != row["sha256"]:
                raise ValueError(f"Unexpected audio for {row['id']}")
            vtt = (flow / "captions" / (row["id"] + ".vtt")).read_text()
            yield row["id"], "automatic Portuguese", audio, caption_text(vtt)


def compare(binary, model, flow):
    env = {k: v for k, v in os.environ.items() if not k.startswith("FSCRIPT_")}
    env.update(UV_OFFLINE="1", HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1")
    with tempfile.TemporaryDirectory() as tmp:
        env["FSCRIPT_CONFIG_FILE"] = str(Path(tmp) / "config.json")
        for name, kind, path, text in inputs(flow):
            reference = normalize(text).split()
            if not reference:
                raise ValueError("Missing reference")
            start = time.monotonic()
            data = subprocess.check_output([str(binary), "--model", model, "--json", "--stdout",
                                            "--quiet", "--no-diarization", "--", str(path)],
                                           env=env, timeout=600)
            wall = time.monotonic() - start
            result = json.loads(data)
            words = normalize(result["text"]).split()
            edits = edit_distance(reference, words)
            yield dict(case=name, captions=kind, audio_s=result["audio_seconds"], model=result["model"],
                       process_s=wall, load_s=result["load_seconds"], asr_s=result["transcribe_seconds"],
                       reference_words=len(reference), edits=edits, disagreement=edits / len(reference),
                       audio_sha256=hashlib.sha256(path.read_bytes()).hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--model", default="parakeet-ultra")
    parser.add_argument("--flow", type=Path, help="Prepared Flow audio, cases.json and nonrolling VTT clips")
    args = parser.parse_args()
    for result in compare(args.binary.resolve(), args.model, args.flow):
        print(json.dumps(result), flush=True)
