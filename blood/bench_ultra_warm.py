"""Compare resident Ultra models on the same eight verified cuts."""

import argparse
import hashlib
import importlib.util
import json
import time
import wave
from pathlib import Path

import mlx.core as mx
import numpy as np

from bench_lanes import verify


def model(name, root, weights):
    spec = importlib.util.spec_from_file_location(name, root / "ultra_lanes.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    engine = mod.Ultra(weights, 8)
    # MLX controls one process-wide allocator even across imported modules.
    # Remember the actual setting left by each worker's constructor.
    engine.benchmark_cache_limit = mx.set_cache_limit(0)
    mx.set_cache_limit(engine.benchmark_cache_limit)
    return engine


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audio", type=Path)
    parser.add_argument("model_dir", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument(
        "--baseline", type=Path, required=True, help="previous build directory"
    )
    parser.add_argument("--q4", type=Path, required=True)
    parser.add_argument("--baseline-q4", type=Path)
    args = parser.parse_args()
    arms = {
        "baseline": model("baseline", args.baseline, args.model_dir),
        "fp16": model("fp16", Path("build").resolve(), args.model_dir),
        "q4": model("q4", Path("build").resolve(), args.q4),
    }
    if args.baseline_q4:
        arms["baseline-q4"] = model("baseline_q4", args.baseline, args.baseline_q4)
    case = json.loads(args.manifest.read_text())
    name = case["case"]
    path = args.audio
    ends = [0] + verify(path, case)[:8]
    assert len(ends) == 9
    with wave.open(str(path)) as w:
        pcm = np.frombuffer(w.readframes(ends[-1]), "<i2").astype(np.float32) / 32768
    traces = {}
    for i in range(1 + 3 * len(arms)):
        order = list(arms)
        j = i % len(arms)
        for variant in order[j:] + order[:j]:
            engine = arms[variant]
            mx.set_cache_limit(engine.benchmark_cache_limit)
            start = time.perf_counter()
            y, n = engine.encoder.encode(pcm, ends)
            mx.eval(y, n)
            mid = time.perf_counter()
            result, _ = engine.decode(y, n)
            end = time.perf_counter()
            del y, n
            digest = hashlib.sha256(json.dumps(result).encode()).hexdigest()
            assert traces.setdefault(variant, digest) == digest
            if variant == "fp16":
                assert result and digest == traces["baseline"]
            if "q4" in traces and "baseline-q4" in traces:
                assert traces["q4"] == traces["baseline-q4"]
            if i:
                print(
                    json.dumps(
                        {
                            "case": name,
                            "trial": i,
                            "variant": variant,
                            "seconds": ends[-1] / 16000,
                            "wall_s": end - start,
                            "encoder_s": mid - start,
                            "decoder_s": end - mid,
                            "trace_sha256": digest,
                        }
                    ),
                    flush=True,
                )


if __name__ == "__main__":
    main()
