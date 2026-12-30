"""Rotate fresh CLI launches with simultaneous process-tree sampling on macOS."""

import argparse
import hashlib
import json
import subprocess
import tempfile
import wave
from pathlib import Path

from bench_lanes import errors, verify, words
from bench_ultra import trial


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audio", type=Path)
    parser.add_argument("model_dir", type=Path)
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--baseline", type=Path, help="previous build/fscript")
    parser.add_argument("--binary", type=Path, default=Path("build/fscript"))
    parser.add_argument("--q4", type=Path, help="packed Ultra directory")
    parser.add_argument(
        "--baseline-q4", type=Path, help="older packed weights for --baseline"
    )
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--lanes", type=int, default=8, choices=range(1, 9))
    args = parser.parse_args()
    if args.runs <= 0:
        parser.error("expected positive trial count")
    with wave.open(str(args.audio)) as wav:
        assert wav.getparams()[:3] == (1, 2, 16000)
        duration = wav.getnframes() / 16000
    meta = {
        "device": subprocess.check_output(
            ["sysctl", "-n", "machdep.cpu.brand_string"], text=True
        ).strip(),
        "audio_s": duration,
        "audio_sha256": hashlib.sha256(args.audio.read_bytes()).hexdigest(),
    }
    arms = [("fp16", args.binary, "ultra", args.model_dir)]
    if args.baseline:
        arms.insert(0, ("baseline", args.baseline, "ultra", args.model_dir))
    if args.baseline_q4:
        if not args.baseline:
            parser.error("--baseline-q4 requires --baseline")
        arms.append(("baseline-q4", args.baseline, "ultra", args.baseline_q4))
    if args.q4:
        arms.append(("q4", args.binary, "ultra", args.q4))
    ends = ref = None
    if args.manifest:
        manifest = json.loads(args.manifest.read_text())
        meta["case"] = manifest["case"]
        ends = verify(args.audio, manifest)
        # Joined LibriSpeech utterances have their own reference boundaries.
        if len(manifest["utterances"]) > 1:
            ends = None
        ref = words(" ".join(u["text"] for u in manifest["utterances"]))
        assert len(ref) == manifest["reference_words"]
        if manifest["language"] == "en":
            for name in ("whisper-base.en", "whisper-small.en"):
                arms.append((name, args.binary, name, None))

    with tempfile.TemporaryDirectory() as temp:
        sampler = Path(temp) / "footprint"
        subprocess.run(
            ["cc", "-O2", Path(__file__).with_name("bench_footprint.c"), "-o", sampler],
            check=True,
        )
        scores = {}
        for i in range(args.runs):
            shift = i % len(arms)
            for label, binary, model, directory in arms[shift:] + arms[:shift]:
                stats = sampler.with_name(f"{i}-{label}.json")
                row, hyp = trial(
                    binary,
                    args.audio,
                    model,
                    args.lanes,
                    directory,
                    duration,
                    ends,
                    wrapper=(sampler, stats),
                )
                if ref:
                    digest = row["text_sha256"]
                    if digest not in scores:
                        scores[digest] = errors(ref, hyp)
                    row["reference_words"] = len(ref)
                    row["errors"] = scores[digest]
                    row["wer"] = row["errors"] / len(ref)
                print(
                    json.dumps(
                        {
                            **meta,
                            "trial": i + 1,
                            "variant": label,
                            **row,
                            **json.loads(stats.read_text()),
                        }
                    ),
                    flush=True,
                )


if __name__ == "__main__":
    main()
