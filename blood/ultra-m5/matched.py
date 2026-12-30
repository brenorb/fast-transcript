"""Run on Apple Silicon from blood/, with a separate 1a7dfef build."""

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime
from pathlib import Path

BASE = "1a7dfef8fb96a6a536a4e82e8cb0cea795602425"
ROOT = Path.cwd()
sys.path.insert(0, str(ROOT))
from bench_lanes import errors, verify, words
from bench_ultra import trial


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def now():
    return datetime.now().astimezone().isoformat(timespec="microseconds")


def read(path):
    return [json.loads(line) for line in Path(path).read_text().splitlines()]


def emit(meta, **row):
    print(json.dumps({**meta, **row}, allow_nan=False), flush=True)


def probe(args, meta, ref, reference):
    binary = args.build / "fscript-metal"
    weights = args.whisper
    if (
        sha(weights)
        != "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002"
    ):
        raise ValueError("expected base.en")
    meta.update(
        model="whisper-base.en",
        model_sha256=sha(weights),
        helper_sha256=sha(binary),
        template_sha256=sha(args.build.parent / "metal_main.blood.in"),
    )
    for n in range(4):
        wav = args.audio if n else ROOT.parent / "tests/fixtures/jfk.wav"
        start = now()
        t = time.perf_counter()
        out = subprocess.check_output([binary, weights, wav, "whisper-base.en", "8"])
        elapsed = time.perf_counter() - t
        finish = now()
        doc = json.loads(out)
        if not n:
            continue
        text = " ".join(s["text"] for s in doc["segments"])
        digest = hashlib.sha256(text.encode()).hexdigest()
        assert digest == ref["text_sha256"]
        segments = hashlib.sha256(
            json.dumps(doc["segments"], sort_keys=True).encode()
        ).hexdigest()
        assert len(doc["ends"]) == 8 and doc["encoder_s"] > 0
        emit(
            meta,
            trial=n,
            started_at=start,
            finished_at=finish,
            helper_s=elapsed,
            load_s=doc["load_s"],
            encoder_s=doc["encoder_s"],
            decoder_s=doc["decoder_s"],
            limited=doc["limited"],
            text_sha256=digest,
            segments_sha256=segments,
            match_segments=segments == ref["segments_sha256"],
            reference_words=len(reference),
            errors=ref["errors"],
            wer=ref["wer"],
        )


def workers(build, stage):
    expected = {x["mode"]: x["worker_sha256"] for x in read("ultra-m1/ab.jsonl")}
    original = (build / "ultra_lanes.py").read_text()
    configs = {
        "stock": original,
        "batch8": original.replace("if x.shape[0] <= 4:", "if x.shape[0] <= 8:"),
        "cache128": original.replace('"ultra-q4-v2": 32', '"ultra-q4-v2": 128'),
    }
    for mode, s in configs.items():
        path = stage / mode
        path.mkdir()
        (path / "lib").symlink_to(build / "lib", target_is_directory=True)
        for name in ("ultra.metal", "fscript"):
            shutil.copy2(build / name, path / name)
        file = path / "ultra_lanes.py"
        file.write_text(s)
        if sha(file) != expected[mode]:
            raise ValueError(f"{mode} worker differs from M1")
    return expected


def compare(args, meta, refs, reference, ends):
    with tempfile.TemporaryDirectory() as folder:
        stage = Path(folder)
        hashes = workers(args.build, stage)
        sampler = stage / "footprint"
        subprocess.run(["cc", "-O2", "bench_footprint.c", "-o", sampler], check=True)
        modes = [
            ("fp16", "stock"),
            ("fp16", "batch8"),
            ("q4", "stock"),
            ("q4", "cache128"),
        ]
        models = {"fp16": args.fp16, "q4": args.q4}
        weights = {k: sha(p / "model.safetensors") for k, p in models.items()}
        for variant, mode in modes:
            subprocess.run(
                [
                    stage / mode / "fscript",
                    ROOT.parent / "tests/fixtures/jfk.wav",
                    "--model",
                    "ultra",
                    "--lanes",
                    "8",
                    "--model-dir",
                    models[variant],
                    "-D",
                    "--json",
                    "--quiet",
                    "--stdout",
                ],
                stdout=subprocess.DEVNULL,
                check=True,
            )
        scores = {}
        for i in range(6):
            order = modes if i % 2 == 0 else modes[::-1]
            for pos, (variant, mode) in enumerate(order, 1):
                stats = stage / f"{i}-{mode}-{variant}"
                ref = refs[variant]
                start = now()
                row, hyp = trial(
                    stage / mode / "fscript",
                    args.audio,
                    "ultra",
                    8,
                    models[variant],
                    ref["audio_s"],
                    ends,
                    wrapper=(sampler, stats),
                )
                finish = now()
                if reference:
                    key = row["text_sha256"]
                    if key not in scores:
                        scores[key] = errors(reference, hyp)
                    row.update(
                        errors=scores[key],
                        reference_words=len(reference),
                        wer=scores[key] / len(reference),
                    )
                emit(
                    meta,
                    variant=variant,
                    mode=mode,
                    trial=i + 1,
                    order=pos,
                    started_at=start,
                    finished_at=finish,
                    worker_sha256=hashes[mode],
                    model_sha256=weights[variant],
                    match_text=row["text_sha256"] == ref["text_sha256"],
                    match_segments=row["segments_sha256"] == ref["segments_sha256"],
                    **row,
                    **json.loads(stats.read_text()),
                )


def main():
    if not __debug__:
        raise RuntimeError("Enable Python assertions")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("audio", type=Path)
    parser.add_argument("--whisper", type=Path)
    parser.add_argument("--fp16", type=Path)
    parser.add_argument("--q4", type=Path)
    args = parser.parse_args()
    args.build = args.build.resolve()
    if not args.whisper and not (args.fp16 and args.q4):
        parser.error("supply --whisper or both --fp16 and --q4")
    for key in (
        "FSCRIPT_PYTHON_BINARY",
        "FSCRIPT_ULTRA_WIDE",
        "FSCRIPT_ULTRA_PARALLEL_LOAD",
    ):
        os.environ.pop(key, None)
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", UV_OFFLINE="1")
    digest = sha(args.audio)
    refs = {
        r["variant"]: r for r in read("ultra-v2.jsonl") if r["audio_sha256"] == digest
    }
    if not refs:
        parser.error("audio outside the matched suite")
    case = refs["q4"].get("case")
    meta = {
        "commit": BASE,
        "device": subprocess.check_output(
            ["sysctl", "-n", "machdep.cpu.brand_string"], text=True
        ).strip(),
        "macos": platform.mac_ver()[0],
        "audio_sha256": digest,
        "audio_s": refs["q4"]["audio_s"],
        "case": case,
        "lanes": 8,
        "runner_sha256": sha(Path(__file__)),
    }
    reference = ends = None
    if case:
        manifest = json.loads(
            (
                ROOT.parent
                / f"experiments/transcription_benchmarks/datasets/unified-v2/{case}.json"
            ).read_text()
        )
        ends = verify(args.audio, manifest)
        reference = words(" ".join(x["text"] for x in manifest["utterances"]))
    if args.whisper:
        probe(args, meta, refs["whisper-base.en"], reference)
    else:
        meta.pop("lanes")
        compare(args, meta, refs, reference, ends)


if __name__ == "__main__":
    main()
