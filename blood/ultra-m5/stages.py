"""Time 1a7dfef encoder stages on eight verified resident TED lanes."""

import argparse
import hashlib
import json
import platform
import subprocess
import time
import wave
from collections import defaultdict
from pathlib import Path

import mlx.core as mx
import numpy as np
from matched import BASE, ROOT, emit, now, read, sha, verify


def instrument(source):
    # Insert barriers at the same projection boundaries as the M1 report.
    def before(anchor, stage, *values):
        nonlocal source
        if source.count(anchor) != 1:
            raise ValueError(f"unknown {stage} boundary")
        hook = f'        mark("{stage}", {", ".join(values)})\n'
        source = source.replace(anchor, hook + anchor)

    before("        # Release FFT scratch", "mel", "x", "lengths")
    before(
        "        if self.position is not None:\n            mx.eval(x)\n        lengths =",
        "front_fused",
        "x",
    )
    before("        b, t = x.shape[:2]", "subsample_rest", "x", "lengths", "valid")
    before("        # Release convolution scratch", "subsample_projection", "x")
    before("        for i, block in enumerate(self.blocks):", "relative", "relative")
    before("        b, t, _ = x.shape", "ff1", "x")
    before("        rel = relative.reshape", "qkv", "q", "k", "v")
    before("        y = mx.fast.scaled_dot_product_attention", "relative_mask", "mask")
    before("        x = x + linear(\n", "attention", "y")
    before("        left, right = mx.split", "attention_out", "x")
    before("        y = mx.conv1d", "conv_in", "y")
    before(
        '        x = x + linear(y, "conv.pointwise_conv2.weight")',
        "conv_depthwise",
        "y",
    )
    before('        return norm(ff(x, "feed_forward2"), "out")', "conv_out", "x")
    return source.replace(
        '        return norm(ff(x, "feed_forward2"), "out")',
        '        x = norm(ff(x, "feed_forward2"), "out")\n        mark("ff2", x)\n        return x',
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("ted", type=Path)
    parser.add_argument("model_dir", type=Path)
    parser.add_argument("precision", choices=["fp16", "q4"])
    args = parser.parse_args()
    manifest = json.loads(
        (
            ROOT.parent
            / "experiments/transcription_benchmarks/datasets/unified-v2/en-ted-ken-robinson.json"
        ).read_text()
    )
    ends = [0, *verify(args.ted, manifest)[:8]]
    if ends[-1] != round(220.86 * 16000):
        raise ValueError("wrong TED cuts")
    with wave.open(str(args.ted)) as wav:
        samples = (
            np.frombuffer(wav.readframes(ends[-1]), "<i2").astype(np.float32) / 32768
        )
    path = args.build.resolve() / "ultra_lanes.py"
    if (
        sha(path)
        != next(r for r in read("ultra-m1/ab.jsonl") if r["mode"] == "stock")[
            "worker_sha256"
        ]
    ):
        raise ValueError("expected the same 1a7dfef worker as M1")
    source = path.read_text()
    profile = instrument(source)
    times = defaultdict(float)
    previous = 0

    def mark(name, *outputs):
        nonlocal previous
        mx.eval(*outputs)
        finish = time.perf_counter()
        times[name] += finish - previous
        previous = finish

    def module(code):
        ns = {"__file__": str(path), "__name__": "stage_worker", "mark": mark}
        exec(compile(code, str(path), "exec"), ns)  # noqa: S102 - pinned worker checked above
        return ns

    normal = module(source)
    traced = module(profile)
    model = normal["Ultra"](args.model_dir, 8)
    encoder = model.encoder
    if encoder.packed != (args.precision == "q4"):
        raise ValueError("wrong precision")
    meta = {
        "commit": BASE,
        "device": subprocess.check_output(
            ["sysctl", "-n", "machdep.cpu.brand_string"], text=True
        ).strip(),
        "macos": platform.mac_ver()[0],
        "audio_sha256": sha(args.ted),
        "audio_s": ends[-1] / 16000,
        "variant": args.precision,
        "worker_sha256": sha(path),
        "runner_sha256": sha(Path(__file__)),
        "instrumented_sha256": hashlib.sha256(profile.encode()).hexdigest(),
        "lanes": 8,
    }
    reference = None
    for n in range(4):
        times.clear()
        measurements = {}
        start = now()
        for mode, method in (("normal", normal), ("profile", traced)):
            # Reuse exactly the same weights for the timed and instrumented methods.
            encoder.__class__ = method["Encoder"]
            t = previous = time.perf_counter()
            y, lengths = encoder.encode(samples, ends)
            mx.eval(y, lengths)
            measurements[mode] = time.perf_counter() - t
            trace = model.decode(y, lengths)[0]
            hashes = (
                hashlib.sha256(np.asarray(y).tobytes()).hexdigest(),
                hashlib.sha256(json.dumps(trace).encode()).hexdigest(),
            )
            if reference is None:
                reference = hashes
            if hashes != reference:
                raise ValueError("stage barriers changed output")
            del y, lengths
        if n:
            emit(
                meta,
                trial=n,
                started_at=start,
                finished_at=now(),
                stage=dict(times),
                encoder_sha256=hashes[0],
                trace=hashes[1],
                **measurements,
            )


if __name__ == "__main__":
    main()
