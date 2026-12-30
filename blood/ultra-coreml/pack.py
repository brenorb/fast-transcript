"""Expand the Q4 projections on this Mac. No recordings are needed."""

import argparse
import hashlib
import sys
from pathlib import Path

import mlx.core as mx
import numpy as np

sys.path.insert(0, str(Path.cwd() / "build"))
from ultra_lanes import Ultra


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("q4", type=Path)
    parser.add_argument("dest", type=Path)
    args = parser.parse_args()
    engine = Ultra(args.q4, 8)
    encoder = engine.encoder
    if encoder.position is None:
        raise ValueError("expected packed Ultra Q4 v2 weights")
    args.dest.mkdir(parents=True, exist_ok=False)
    for i, block in enumerate(encoder.blocks):
        weights = {}
        for k, v in block.items():
            if k.endswith((".biases", ".scales")):
                continue
            if v.dtype == mx.uint32:
                v = mx.dequantize(
                    v, block[k + ".scales"], block[k + ".biases"], bits=4, group_size=64
                )
            weights[k] = np.asarray(v)
        # 751 offsets centered on the precomputed zero at index 387.
        np.savez(
            args.dest / f"block-{i}.npz",
            pos=np.asarray(encoder.position[i, 12:763]),
            **weights,
        )
    with (args.q4 / "model.safetensors").open("rb") as f:
        (args.dest / "source.sha256").write_text(
            hashlib.file_digest(f, "sha256").hexdigest()
        )


if __name__ == "__main__":
    main()
