"""Measure fresh CLI runs on the same Ultra Q4 v2 weights and alternate order."""

import argparse
import hashlib
import json
import os
import subprocess
import tempfile
import wave
from pathlib import Path

from bench_lanes import errors, verify, words
from bench_ultra import trial


def check_portuguese(digest, case, row, *, device=None):
    """Reject any change to Portuguese text or timing during a Q4 speed trial."""
    root = Path(__file__).parent
    # Floating-point results differ across chips. Prefer a measured control
    # from this device. The M1 series has no 15-second trial, so retain the
    # existing cross-chip check where a local reference is still missing.
    sources = [root / "ultra-v2.jsonl"]
    if device == "Apple M1":
        sources.insert(0, root / "ultra-m1/trials.jsonl")
    for path in sources:
        with path.open() as source:
            for ref in map(json.loads, source):
                clip = ref.get("case")
                if ref["variant"] != "q4" or clip not in (None, "pt-15s", "pt-5min"):
                    continue
                if ref["audio_sha256"] != digest and (not case or case != clip):
                    continue
                for field in ("text_sha256", "segments_sha256"):
                    if row.get(field) != ref[field]:
                        name = clip or "Cozinha de Pedra"
                        raise ValueError(
                            f"{name}: Q4 Portuguese {field} changed. Review the transcript before comparing speed."
                        )
                return


def resident(args, ends, meta):
    """Alternate schedules on one loaded model with identical verified input."""
    import time

    import mlx.core as mx
    import numpy as np

    from bench_ultra_warm import model

    if not ends or len(ends) < 8:
        raise ValueError(
            "resident trials require a manifest with eight contiguous lanes"
        )
    cuts = [0, *ends[:8]]
    with wave.open(str(args.audio)) as f:
        pcm = np.frombuffer(f.readframes(cuts[-1]), "<i2").astype(np.float32) / 32768
    candidate = "bands" if args.bands else "compact" if args.compact else "wide"
    os.environ["FSCRIPT_ULTRA_WIDE"] = candidate if args.compact else "1"
    engine = model("resident", args.binary.resolve().parent, args.weights)
    if not engine.encoder.wide:
        raise ValueError("expected Ultra Q4 v2 weights")
    reference = None
    for i in range(args.runs + 1):
        for wide in (True, False) if i % 2 else (False, True):
            engine.encoder.wide = wide
            mx.reset_peak_memory()
            start = time.perf_counter()
            y, lengths = engine.encoder.encode(pcm, cuts)
            mx.eval(y, lengths)
            mid = time.perf_counter()
            trace, _ = engine.decode(y, lengths)
            end = time.perf_counter()
            peak = mx.get_peak_memory()
            cache = mx.get_cache_memory()
            encoded = np.asarray(y)
            if args.compact:
                # The decoder only reads each lane up to its valid length.
                valid = np.arange(encoded.shape[1]) < np.asarray(lengths)[:, None]
                encoded = encoded[valid]
            hashes = (
                hashlib.sha256(encoded.tobytes()).hexdigest(),
                hashlib.sha256(json.dumps(trace).encode()).hexdigest(),
            )
            del y, lengths, encoded
            if reference is None:
                reference = hashes
            assert hashes == reference
            if i:
                print(
                    json.dumps(
                        {
                            **meta,
                            "trial": i,
                            "variant": candidate if wide else "q4",
                            "batch_s": cuts[-1] / 16000,
                            "wall_s": end - start,
                            "encoder_s": mid - start,
                            "decoder_s": end - mid,
                            "mlx_peak_bytes": peak,
                            "mlx_cache_bytes": cache,
                            "encoder_sha256": hashes[0],
                            "trace_sha256": hashes[1],
                        }
                    ),
                    flush=True,
                )


def main():
    if not __debug__:
        raise RuntimeError("run with assertions enabled")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audio", type=Path)
    parser.add_argument("weights", type=Path)
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--binary", type=Path, default=Path("build/fscript"))
    parser.add_argument("--baseline", type=Path, default=Path("build/fscript"))
    parser.add_argument("--runs", type=int, default=4)
    parser.add_argument(
        "--resident",
        action="store_true",
        help="time the first eight verified lanes after a warmup",
    )
    parser.add_argument(
        "--parallel-load",
        action="store_true",
        help="compare parallel and serial Q4 startup instead of encoder schedules",
    )
    parser.add_argument(
        "--compact",
        action="store_true",
        help="compare Q4 schedules with the compact encoder on matched local weights",
    )
    parser.add_argument(
        "--bands",
        action="store_true",
        help="compare stock, compact and four-band Q4 attention",
    )
    args = parser.parse_args()
    if args.bands:
        args.compact = True
    if args.compact and args.parallel_load:
        parser.error("compare only one change at a time")
    if args.parallel_load and args.resident:
        parser.error("startup comparison requires fresh processes")
    if args.runs < 1:
        parser.error("positive run count required")
    config = json.loads((args.weights / "config.json").read_text())
    if config.get("fscript_format") != "ultra-q4-v2":
        parser.error("the wide path requires Q4 v2 weights")
    with wave.open(str(args.audio)) as f:
        assert f.getparams()[:3] == (1, 2, 16000)
        duration = f.getnframes() / 16000
    ref = ends = None
    case = None
    candidate = "parallel" if args.parallel_load else "wide"
    arms = ["q4", "wide", "compact"] if args.compact else ["q4", candidate]
    if args.bands:
        arms = ["q4", "compact", "bands"]
    if args.manifest:
        manifest = json.loads(args.manifest.read_text())
        case = manifest["case"]
        ends = verify(args.audio, manifest)
        if len(manifest["utterances"]) > 1:
            ends = None
        ref = words(" ".join(u["text"] for u in manifest["utterances"]))
        assert len(ref) == manifest["reference_words"]
        if manifest["language"] == "en" and not args.compact:
            arms.extend(["whisper-base.en", "whisper-small.en"])
    digest = hashlib.sha256(args.audio.read_bytes()).hexdigest()
    device = subprocess.check_output(
        ["sysctl", "-n", "machdep.cpu.brand_string"], text=True
    ).strip()
    meta = {"device": device, "case": case, "audio_sha256": digest, "audio_s": duration}
    if args.compact:
        worker = args.binary.resolve().with_name("ultra_lanes.py")
        if (
            worker.read_bytes()
            != Path(__file__).with_name("ultra_lanes.py").read_bytes()
        ):
            parser.error("rebuild fscript before comparing compact batches")
        meta["worker_sha256"] = hashlib.sha256(worker.read_bytes()).hexdigest()
        with (args.weights / "model.safetensors").open("rb") as f:
            meta["model_sha256"] = hashlib.file_digest(f, "sha256").hexdigest()
    os.environ["FSCRIPT_ULTRA_PARALLEL_LOAD"] = "0"
    if args.resident:
        resident(args, ends, meta)
        return
    with tempfile.TemporaryDirectory() as td:
        sampler = Path(td) / "footprint"
        subprocess.run(
            ["cc", "-O2", Path(__file__).with_name("bench_footprint.c"), "-o", sampler],
            check=True,
        )
        scores = {}
        control = None
        for i in range(args.runs):
            j = (i // 2) % len(arms)
            order = arms[j:] + arms[:j]
            for index, label in enumerate(order if i % 2 == 0 else reversed(order), 1):
                stats = Path(td) / f"{i}-{label}"
                model = label if label.startswith("whisper-") else "ultra"
                os.environ["FSCRIPT_ULTRA_WIDE"] = (
                    label
                    if label in ("compact", "bands")
                    else str(int(label == "wide"))
                )
                os.environ["FSCRIPT_ULTRA_PARALLEL_LOAD"] = str(
                    int(label == "parallel")
                )
                exe = (
                    args.binary if args.compact or label == candidate else args.baseline
                )
                row, hyp = trial(
                    exe,
                    args.audio,
                    model,
                    8,
                    args.weights,
                    duration,
                    ends,
                    wrapper=(sampler, stats),
                )
                if args.compact:
                    row["order"] = index
                    check = tuple(
                        row[k]
                        for k in (
                            "text_sha256",
                            "segments_sha256",
                            "steps",
                            "joint_calls",
                            "last_segment_s",
                        )
                    )
                    if i == 0 and index == 1:
                        control = check
                    if check != control:
                        raise ValueError(f"{label} changed Q4 output or decoding work")
                if model == "ultra":
                    check_portuguese(digest, case, row, device=device)
                if ref:
                    sha = row["text_sha256"]
                    if sha not in scores:
                        scores[sha] = errors(ref, hyp)
                    row.update(
                        errors=scores[sha],
                        reference_words=len(ref),
                        wer=scores[sha] / len(ref),
                    )
                print(
                    json.dumps(
                        dict(
                            **meta,
                            trial=i + 1,
                            variant=label,
                            **row,
                            **json.loads(stats.read_text()),
                        )
                    ),
                    flush=True,
                )


if __name__ == "__main__":
    main()
