"""Check every token and duration on the same eight encoder outputs and time warm decodes."""

import argparse
import hashlib
import itertools
import json
import statistics
import sys
import time
import wave
from pathlib import Path

import mlx.core as mx
import numpy as np

from bench_lanes import verify


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audio", type=Path)
    parser.add_argument("model_dir", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--build", type=Path, default=Path("build"))
    args = parser.parse_args()
    sys.path.insert(0, str(args.build.resolve()))
    from ultra_lanes import Ultra

    manifest = json.loads(args.manifest.read_text())
    cuts = [0, *verify(args.audio, manifest)[:8]]
    if len(cuts) != 9:
        parser.error("expected a case with at least eight parts")
    with wave.open(str(args.audio)) as f:
        pcm = np.frombuffer(f.readframes(cuts[-1]), "<i2").astype(np.float32) / 32768
    single, packed = Ultra(args.model_dir, 1), Ultra(args.model_dir, 8)
    encoded, lengths = packed.encoder.encode(pcm, cuts)
    mx.eval(encoded, lengths)
    x = np.ascontiguousarray(encoded)
    valid = np.ascontiguousarray(lengths)

    def run(engine):
        start = time.perf_counter()
        decisions = []
        for i in range(0, 8, engine.lanes):
            rows, _ = engine.decode(
                x[i : i + engine.lanes], valid[i : i + engine.lanes]
            )
            decisions.extend(rows)
        return decisions, time.perf_counter() - start

    reference, _ = run(single)
    assert run(packed)[0] == reference
    assert packed.decode(x[:3], valid[:3])[0] == reference[:3]
    assert packed.decode(x[::-1], valid[::-1])[0] == reference[::-1]
    assert all(
        sum(duration for _, duration in row) >= n for row, n in zip(reference, valid)
    )
    times = {1: [], 8: []}
    for trial in range(10):
        for engine in (single, packed) if trial % 2 else (packed, single):
            result, wall = run(engine)
            assert result == reference
            times[engine.lanes].append(wall)
    digest = hashlib.sha256(
        np.array(list(itertools.chain.from_iterable(reference)), dtype="<u4").tobytes()
    ).hexdigest()
    print(
        json.dumps(
            {
                "case": manifest["case"],
                "audio_s": cuts[-1] / 16000,
                "steps": list(map(len, reference)),
                "trace_sha256": digest,
                "seconds": times,
                "speedup": statistics.median(times[1]) / statistics.median(times[8]),
            }
        )
    )


if __name__ == "__main__":
    main()
