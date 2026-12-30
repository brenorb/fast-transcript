"""Exercise the resident MLX encoder on real, variable-length lane batches.

Run with the pinned Ultra worker environment from blood/ after ./build.sh.
This checks MLX allocations, not the entire CLI process footprint.
"""

import argparse
import itertools
import json
import sys
import wave
from pathlib import Path

from bench_lanes import verify


def check_front(model, pcm, cuts):
    """Compare the Metal kernel with the two original MLX convolutions."""
    import mlx.core as mx

    from ultra_lanes import subsample

    encoder = model.encoder
    features, sizes = encoder.features(pcm, cuts)
    for height in (3, 4, 5, 6, 7, 64, features.shape[1]):
        x = features[:4, :height, :]
        lengths = mx.minimum(
            sizes[:4],
            mx.array([height - 1, 2, max(2, height // 2), height - 1], mx.int32),
        )
        x = mx.where(mx.arange(height)[None, :, None] < lengths[:, None, None], x, 0)
        actual = subsample(encoder.front, encoder.params, x, lengths)
        expected = x[..., None]
        for layer in (0, 2):
            prefix = f"encoder.subsampling.layers.{layer}."
            weight = encoder.weights[prefix + "weight"].transpose(0, 2, 3, 1)
            expected = mx.conv2d(
                expected, weight, stride=2, padding=1, groups=1 if layer == 0 else 256
            )
            expected = expected + encoder.weights[prefix + "bias"]
            lengths = (lengths + 1) // 2
            expected = (
                expected
                * (mx.arange(expected.shape[1])[None, :] < lengths[:, None])[
                    :, :, None, None
                ]
            )
            if layer == 0:
                expected = mx.maximum(expected, 0)
        assert mx.array_equal(actual, expected).item(), height


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audio", type=Path)
    parser.add_argument("model_dir", type=Path)
    parser.add_argument("manifest", type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(Path("build").resolve()))
    import mlx.core as mx
    import numpy as np

    from ultra_lanes import Ultra

    manifest = json.loads(args.manifest.read_text())
    ends = verify(args.audio, manifest)
    if len(ends) < 8:
        parser.error("use the TED or five-minute Portuguese recording")
    model = Ultra(args.model_dir, 8)
    weights = mx.get_active_memory()
    layout = json.loads((args.model_dir / "config.json").read_text()).get(
        "fscript_format"
    )
    packed = layout is not None
    # A compressed model must remain packed between projections.
    assert weights < (420 if packed else 1250) * 2**20
    mx.reset_peak_memory()
    records = []
    # Exercise both sides of the four-row split and a partial second batch.
    for count in (8, 5, 7, 4, 1, 8):
        cuts = [0, *ends[:count]]
        with wave.open(str(args.audio)) as wav:
            pcm = (
                np.frombuffer(wav.readframes(cuts[-1]), "<i2").astype(np.float32)
                / 32768
            )
        encoded, lengths = model.encoder.encode(pcm, cuts)
        mx.eval(encoded, lengths)
        expected = [((b - a) // 160 + 7) // 8 for a, b in itertools.pairwise(cuts)]
        assert lengths.tolist() == expected
        rows, _ = model.decode(encoded, lengths)
        assert len(rows) == count
        assert all(sum(dt for _, dt in row) >= n for row, n in zip(rows, expected))
        if not records:
            first = rows
        elif count == 8:
            assert rows == first
        del encoded, lengths
        cache = mx.get_cache_memory()
        scratch = mx.get_peak_memory() - weights
        records.append(
            {"lanes": count, "cache_bytes": cache, "peak_extra_bytes": scratch}
        )
        # MLX reclaims excess on the next allocation, so allow slack above
        # the target. Neither limit grows with the number of batches.
        assert cache <= (112 if packed else 256) * 2**20, records
        assert scratch <= (256 if layout == "ultra-q4-v2" else 1024) * 2**20, records
    check_front(model, pcm, cuts)
    print(
        json.dumps(
            {"case": manifest["case"], "loaded_bytes": weights, "batches": records}
        )
    )


if __name__ == "__main__":
    main()
