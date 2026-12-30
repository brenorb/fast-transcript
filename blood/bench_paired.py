"""Run the three shared recordings on one chip, with balanced fresh CLI launches."""

import argparse
import hashlib
import json
import os
import platform
import subprocess
import tempfile
import wave
from datetime import datetime
from pathlib import Path

from bench_lanes import errors, verify, words
from bench_ultra import trial

ROOT = Path(__file__).resolve().parent
TED = "en-ted-ken-robinson"
PT = "pt-5min"
SERIES = {
    "Apple M1": ("ultra-m1/trials.jsonl", "ultra-m1/matched/ab.jsonl"),
    "Apple M5 Max": ("ultra-v2.jsonl", "ultra-m5/ab.jsonl"),
}
WHISPER = {
    "whisper-base.en": "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002",
    "whisper-small.en": "c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d",
}


def orders(case, fp16_pairs=0):
    if fp16_pairs:
        pair = ["fp16", "mapped-fp16"]
        return [pair[::-1] if i % 2 else pair[:] for i in range(fp16_pairs)]

    # Even-sized Williams design. Each arm occupies each slot once and
    # immediately follows every other arm once across the rounds.
    arms = ["q4", "fp16", "compact", "bands"]
    if case == TED:
        arms.extend(WHISPER)
    n = len(arms)
    offsets = [0, 1, -1, 2, -2, 3][:n]
    return [[arms[(i + j) % n] for j in offsets] for i in range(n)]


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def controls(device, expected):
    if device != expected:
        raise ValueError(f"requested {expected}, detected {device}")
    trials, matched = SERIES[device]
    refs = {}
    for row in map(json.loads, (ROOT / trials).read_text().splitlines()):
        if row["device"] == device and row["trial"] == 1:
            refs[row.get("case"), row["variant"]] = row
    models = dict(WHISPER)
    for row in map(json.loads, (ROOT / matched).read_text().splitlines()):
        if row["device"] == device:
            models[row["variant"]] = row["model_sha256"]
    return refs, models


def control_for(label):
    if label == "mapped-fp16":
        return "fp16"
    return "q4" if label in ("compact", "bands") else label


def validate(row, ref):
    for field in (
        "device",
        "case",
        "audio_sha256",
        "audio_s",
        "lanes",
        "model",
        "runtime",
        "text_sha256",
        "segments_sha256",
        "last_segment_s",
        "steps",
        "joint_calls",
        "reference_words",
        "errors",
    ):
        if row.get(field) != ref.get(field):
            raise ValueError(
                f"{row['variant']} changed {field} on {row['case'] or 'lecture'}"
            )
    if row["warnings"] or row["tree_peak_bytes"] <= 0:
        raise ValueError("unexpected CLI warning or missing footprint")


def launch(label, weights, cli, audio, seconds, ends=None, *, wrapper=()):
    arm = control_for(label)
    mode = "fp16" if label == "mapped-fp16" else label
    os.environ["FSCRIPT_ULTRA_WIDE"] = mode if label != arm else "0"
    model = label if label in WHISPER else "ultra"
    return trial(cli, audio, model, 8, weights.get(arm), seconds, ends, wrapper=wrapper)


def now():
    return datetime.now().astimezone().isoformat()


def main():
    if not __debug__:
        raise RuntimeError("run with assertions enabled")
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--device", choices=SERIES, required=True)
    p.add_argument(
        "--fp16-pairs", type=int, default=0,
        help="compare original and mapped FP16 in N alternating pairs per supplied WAV",
    )
    p.add_argument("--fp16", required=True, type=Path)
    for key in ("ted", "pt", "lecture", "q4"):
        p.add_argument("--" + key, type=Path)
    args = p.parse_args()
    if args.fp16_pairs < 0 or args.fp16_pairs % 2:
        p.error("use an even number of FP16 pairs")
    inputs = [(TED, args.ted), (PT, args.pt), (None, args.lecture)]
    if args.fp16_pairs:
        if not any(path for _, path in inputs):
            p.error("supply at least one WAV for the FP16 comparison")
    elif not args.q4 or not all(path for _, path in inputs):
        p.error("the full comparison requires --q4, --ted, --pt and --lecture")
    device = subprocess.check_output(
        ["sysctl", "-n", "machdep.cpu.brand_string"], text=True
    ).strip()
    refs, models = controls(device, args.device)
    build = ROOT / "build"
    cli = build / "fscript"
    worker = build / "ultra_lanes.py"
    if sha(worker) != sha(ROOT / worker.name):
        p.error("rebuild the Ultra worker")
    weights = {"fp16": args.fp16}
    if args.fp16_pairs:
        models = {"fp16": models["fp16"]}
    else:
        weights["q4"] = args.q4
    for name in weights:
        layout = "ultra-q4-v2" if name == "q4" else None
        config = json.loads((weights[name] / "config.json").read_text())
        if config.get("fscript_format") != layout:
            p.error(f"unexpected {name} configuration")
    for name, digest in models.items():
        path = (
            weights[name] / "model.safetensors"
            if name in weights
            else build / "whisper-models" / f"ggml-{name.removeprefix('whisper-')}.bin"
        )
        if sha(path) != digest:
            p.error(f"unexpected {name} weights on {device}")
    recordings = {}
    for case, path in inputs:
        if path is None:
            continue
        digest = sha(path)
        if digest != refs[case, "q4"]["audio_sha256"]:
            p.error(f"unexpected audio for {case or 'lecture'}")
        ends = reference = None
        if case:
            manifest = json.loads(
                (
                    ROOT.parent
                    / "experiments/transcription_benchmarks/datasets/unified-v2"
                    / f"{case}.json"
                ).read_text()
            )
            ends = verify(path, manifest)
            reference = words(" ".join(u["text"] for u in manifest["utterances"]))
        recordings[case] = (path, digest, ends, reference)
    meta = {
        "device": device,
        "macos": platform.mac_ver()[0],
        "worker_sha256": sha(worker),
        "runner_sha256": sha(Path(__file__)),
        "cli_sha256": sha(cli),
        "commit": subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True
        ).strip(),
    }
    if not args.fp16_pairs:
        meta["helper_sha256"] = sha(build / "fscript-metal")
    os.environ.update(
        UV_OFFLINE="1",
        HF_HUB_OFFLINE="1",
        TRANSFORMERS_OFFLINE="1",
        FSCRIPT_ULTRA_PARALLEL_LOAD="0",
    )
    os.environ.pop("FSCRIPT_PYTHON_BINARY", None)
    with tempfile.TemporaryDirectory() as td:
        sampler = Path(td) / "footprint"
        subprocess.run(
            ["cc", "-O2", ROOT / "bench_footprint.c", "-o", sampler], check=True
        )
        warm = ROOT.parent / "tests/fixtures/jfk.wav"
        with wave.open(str(warm)) as wav:
            seconds = wav.getnframes() / wav.getframerate()
        for label in orders(TED, args.fp16_pairs)[0]:
            launch(label, weights, cli, warm, seconds)
        for case, (path, digest, ends, reference) in recordings.items():
            scores = {}
            for i, order in enumerate(orders(case, args.fp16_pairs), 1):
                for j, label in enumerate(order, 1):
                    arm = control_for(label)
                    ref = refs[case, arm]
                    stats = Path(td) / f"{case}-{i}-{j}"
                    start = now()
                    result, hyp = launch(
                        label,
                        weights,
                        cli,
                        path,
                        ref["audio_s"],
                        ends,
                        wrapper=(sampler, stats),
                    )
                    row = dict(
                        **meta,
                        case=case,
                        audio_sha256=digest,
                        audio_s=ref["audio_s"],
                        model_sha256=models[arm],
                        variant=label,
                        trial=i,
                        order=j,
                        started_at=start,
                        finished_at=now(),
                        **result,
                        **json.loads(stats.read_text()),
                    )
                    if reference:
                        key = row["text_sha256"]
                        if key not in scores:
                            scores[key] = errors(reference, hyp)
                        row.update(
                            errors=scores[key],
                            reference_words=len(reference),
                            wer=scores[key] / len(reference),
                        )
                    validate(row, ref)
                    print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()
