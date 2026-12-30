"""Rotate fresh-process local GPU trials. No build, downloads or scoring in wall time."""

import argparse
import hashlib
import itertools
import json
import subprocess
import time
import wave
from pathlib import Path

from bench_lanes import errors, verify, words


def trial(binary, audio, model, lanes, directory, duration, ends, *, wrapper=()):
    cmd = [binary, audio, "--model", model, "--json", "--quiet", "-D", "--stdout"]
    if model == "ultra":
        cmd.extend(["--model-dir", directory])
        if not lanes:
            cmd.extend(["--device", "mps"])
    if lanes:
        cmd.extend(["--lanes", str(lanes)])
    start = time.perf_counter()
    p = subprocess.run([*wrapper, *cmd], capture_output=True, check=False)
    wall = time.perf_counter() - start
    if p.returncode:
        raise RuntimeError(p.stderr.decode()[-2000:])
    doc = json.loads(p.stdout)
    chunks = doc["chunks"]
    assert doc["audio_seconds"] == duration
    assert abs(chunks[-1]["end_s"] - duration) < 1 / 16000
    assert doc["text"] == " ".join(s["text"] for s in doc["segments"])
    assert all(
        0 <= s["start_s"] <= s["end_s"] <= duration + 1 / 16000 for s in doc["segments"]
    )
    hyp = words(doc["text"])
    row = {
        "model": model,
        "lanes": lanes,
        "runtime": doc["model"]["runtime"],
        "wall_s": wall,
        "rtfx": duration / wall,
        "load_s": doc["load_seconds"],
        "transcribe_s": doc["transcribe_seconds"],
        "words": len(hyp),
        "last_segment_s": doc["segments"][-1]["end_s"],
        "text_sha256": hashlib.sha256(doc["text"].encode()).hexdigest(),
        "warnings": p.stderr.decode().splitlines(),
    }
    if wrapper:
        row["segments_sha256"] = hashlib.sha256(
            json.dumps(doc["segments"], sort_keys=True).encode()
        ).hexdigest()
    if lanes:
        batches = [c["batch"] for c in chunks]
        assert chunks[0]["start_s"] == 0
        assert all(a["end_s"] == b["start_s"] for a, b in itertools.pairwise(chunks))
        row["decoder_s"] = sum(b["decoder_seconds"] for b in batches)
        # Older Whisper helpers did not report encoding. Keep that field absent.
        if model == "ultra" or all("encoder_seconds" in b for b in batches):
            row["encoder_s"] = sum(b["encoder_seconds"] for b in batches)
        if model == "ultra":
            cuts = [round(end * 16000) for b in batches for end in b["lane_ends_s"]]
            if ends:
                assert cuts == ends
            assert cuts[-1] == round(duration * 16000)
            steps = [b["lane_steps"] for b in batches]
            assert all(
                len(v) == len(b["lane_ends_s"]) <= lanes
                and min(v) > 0
                and b["joint_calls"] == 16 * ((max(v) + 15) // 16)
                for b, v in zip(batches, steps)
            )
            row["steps"] = sum(map(sum, steps))
            row["joint_calls"] = sum(b["joint_calls"] for b in batches)
            row["eight_active"] = sum(min(v) for v in steps if len(v) == 8)
    return row, hyp


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audio", type=Path)
    parser.add_argument("model_dir", type=Path)
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--binary", type=Path, default=Path("build/fscript"))
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    with wave.open(str(args.audio)) as f:
        assert f.getparams()[:3] == (1, 2, 16000)
        duration = f.getnframes() / 16000
    device = subprocess.check_output(
        ["sysctl", "-n", "machdep.cpu.brand_string"], text=True
    ).strip()
    meta = {
        "device": device,
        "audio_s": duration,
        "audio_sha256": hashlib.sha256(args.audio.read_bytes()).hexdigest(),
    }
    arms = [("ultra", None), ("ultra", 1), ("ultra", 8)]
    ends = ref = None
    if args.manifest:
        manifest = json.loads(args.manifest.read_text())
        meta["case"] = manifest["case"]
        ends = verify(args.audio, manifest)
        ref = words(" ".join(u["text"] for u in manifest["utterances"]))
        assert len(ref) == manifest["reference_words"]
        if manifest["language"] == "en":
            arms.extend([("whisper-base.en", 8), ("whisper-small.en", 8)])
    for i in range(args.runs):
        shift = i % len(arms)
        for model, lanes in arms[shift:] + arms[:shift]:
            row, hyp = trial(
                args.binary, args.audio, model, lanes, args.model_dir, duration, ends
            )
            if ref:
                row["reference_words"] = len(ref)
                row["errors"] = errors(ref, hyp)
                row["wer"] = row["errors"] / len(ref)
            print(json.dumps({**meta, "trial": i + 1, **row}), flush=True)


if __name__ == "__main__":
    main()
