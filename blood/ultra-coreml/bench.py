"""Compare stock Q4 and Core ML on the three offline, device-matched controls."""

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

ROOT = Path.cwd()
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))
from bench_lanes import verify, words
from bench_ultra import trial
from score import word_edits


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def stage(build, folder):
    for name in ("fscript", "ultra.metal"):
        shutil.copy2(build / name, folder / name)
    (folder / "lib").symlink_to((build / "lib").resolve(), target_is_directory=True)
    shutil.copy2(build / "ultra_lanes.py", folder / "stock.py")
    shutil.copy2(HERE / "worker.py", folder / "ultra_lanes.py")
    subprocess.run(
        [
            "xcrun",
            "clang++",
            "-O3",
            "-std=c++17",
            "-mmacosx-version-min=15.0",
            "-fobjc-arc",
            "-dynamiclib",
            HERE / "bridge.mm",
            "-framework",
            "CoreML",
            "-framework",
            "Foundation",
            "-o",
            folder / "bridge.dylib",
        ],
        check=True,
    )
    subprocess.run(
        ["cc", "-O2", "bench_footprint.c", "-o", folder / "footprint"], check=True
    )


def measure(args, folder):
    device = subprocess.check_output(
        ["sysctl", "-n", "machdep.cpu.brand_string"], text=True
    ).strip()
    prior = {"Apple M1": "ultra-m1/trials.jsonl", "Apple M5 Max": "ultra-v2.jsonl"}[
        device
    ]
    refs = {
        r.get("case"): r
        for r in map(json.loads, Path(prior).read_text().splitlines())
        if r["variant"] == "q4"
    }
    weights = sha(args.q4 / "model.safetensors")
    if weights != (args.compiled / "source.sha256").read_text().strip():
        raise ValueError("compiled graphs do not match the supplied weights")
    os.environ.update(
        COREML_DIR=str(args.compiled.resolve()),
        FSCRIPT_ULTRA_WIDE="0",
        FSCRIPT_ULTRA_PARALLEL_LOAD="0",
    )
    build = ROOT / "build"
    if sha(build / "ultra_lanes.py") != sha(ROOT / "ultra_lanes.py"):
        raise ValueError("rebuild fscript first")
    stage(build, folder)
    arms = [("q4", build / "fscript"), ("coreml", folder / "fscript")]
    meta = {
        "device": device,
        "os": platform.mac_ver()[0],
        "model_sha256": weights,
        "worker_sha256": sha(build / "ultra_lanes.py"),
        "probe_sha256": sha(HERE / "worker.py"),
        "bridge_sha256": sha(HERE / "bridge.mm"),
    }
    for case, audio in [
        ("en-ted-ken-robinson", args.ted),
        ("pt-5min", args.pt),
        (None, args.lecture),
    ]:
        ref = refs[case]
        if sha(audio) != ref["audio_sha256"]:
            raise ValueError(f"unexpected audio for {case or 'lecture'}")
        with wave.open(str(audio)) as f:
            seconds = f.getnframes() / f.getframerate()
        ends = reference = None
        if case:
            suite = (
                ROOT.parent / "experiments/transcription_benchmarks/datasets/unified-v2"
            )
            manifest = json.loads((suite / f"{case}.json").read_text())
            ends = verify(audio, manifest)
            reference = words(" ".join(u["text"] for u in manifest["utterances"]))
            assert len(reference) == manifest["reference_words"]
        scores = {}
        for i in range(args.runs):
            for order, (label, binary) in enumerate(
                arms if i % 2 == 0 else reversed(arms), 1
            ):
                stats = folder / f"{case}-{i}-{label}.json"
                row, hyp = trial(
                    binary,
                    audio,
                    "ultra",
                    8,
                    args.q4,
                    seconds,
                    ends,
                    wrapper=(folder / "footprint", stats),
                )
                same_text = row["text_sha256"] == ref["text_sha256"]
                same_segments = row["segments_sha256"] == ref["segments_sha256"]
                if label == "q4" and not (same_text and same_segments):
                    raise ValueError(f"stock output drift on {case or 'lecture'}")
                if reference:
                    key = row["text_sha256"]
                    if key not in scores:
                        scores[key] = word_edits(reference, hyp)
                    row.update(
                        **scores[key],
                        reference_words=len(reference),
                        wer=scores[key]["errors"] / len(reference),
                    )
                # Avoid printing command diagnostics containing local paths.
                row["warning_count"] = len(row.pop("warnings"))
                row["runtime"] = "ultra-metal" if label == "q4" else "coreml-metal"
                print(
                    json.dumps(
                        {
                            **meta,
                            **row,
                            **json.loads(stats.read_text()),
                            "case": case,
                            "audio_sha256": ref["audio_sha256"],
                            "audio_s": seconds,
                            "variant": label,
                            "trial": i + 1,
                            "order": order,
                            "same_text": same_text,
                            "same_segments": same_segments,
                        }
                    ),
                    flush=True,
                )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("q4", "compiled", "ted", "pt", "lecture"):
        parser.add_argument(key, type=Path)
    parser.add_argument("--runs", type=int, default=6)
    args = parser.parse_args()
    if args.runs < 2 or args.runs % 2 or not __debug__:
        parser.error("use an even number of runs with assertions enabled")
    with tempfile.TemporaryDirectory() as td:
        measure(args, Path(td))


if __name__ == "__main__":
    main()
