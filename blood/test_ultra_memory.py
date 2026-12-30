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
    packed = (
        json.loads((args.model_dir / "config.json").read_text()).get("fscript_format")
        == "ultra-q4-v1"
    )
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
        assert scratch <= 1024 * 2**20, records
    print(
        json.dumps(
            {"case": manifest["case"], "loaded_bytes": weights, "batches": records}
        )
    )


if __name__ == "__main__":
    main()
