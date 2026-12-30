"""Check mapped Q4 and FP16 weights. Run in the pinned MLX environment."""

import json
import os
import tempfile
import unittest
from importlib.util import find_spec
from pathlib import Path


@unittest.skipUnless(find_spec("mlx"), "requires the pinned MLX runtime")
class PackedWeights(unittest.TestCase):
    def test_dtypes_shapes_and_ownership(self):
        import mlx.core as mx

        from ultra_lanes import mapped_weights

        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "test.safetensors"
            weights = {
                "w": mx.arange(2048, dtype=mx.uint32).reshape(128, 16),
                "bias": mx.array(1.5, mx.float16),
                "scalar": mx.array(3, mx.int64),
                "vector": mx.arange(7, dtype=mx.float32),
            }
            mx.save_safetensors(str(path), weights)
            original = path.read_bytes()
            values = mapped_weights(path)
            self.assertEqual(values.keys(), weights.keys())
            for k, v in values.items():
                self.assertEqual(v.dtype, weights[k].dtype)
                self.assertEqual(v.shape, weights[k].shape)
                self.assertTrue(mx.array_equal(v, weights[k]).item())
            self.assertEqual(original, path.read_bytes())

    def test_bad_spans(self):
        from ultra_lanes import mapped_weights

        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "test.safetensors"
            for offsets in ([0, 65536], [4, 12], [-4, 4], [8, 12], [8, 18], [10, 18]):
                with self.subTest(offsets=offsets):
                    header = (
                        json.dumps(
                            {
                                "a": {
                                    "dtype": "U32",
                                    "shape": [2],
                                    "data_offsets": [0, 8],
                                },
                                "b": {
                                    "dtype": "U32",
                                    "shape": [2],
                                    "data_offsets": offsets,
                                },
                            }
                        )
                        .encode()
                        .ljust(256)
                    )
                    path.write_bytes(
                        len(header).to_bytes(8, "little") + header + bytes(16)
                    )
                    with self.assertRaises(ValueError):
                        mapped_weights(path)


@unittest.skipUnless(os.getenv("FSCRIPT_TEST_FP16"), "set FSCRIPT_TEST_FP16 to original Ultra weights")
class MappedFP16(unittest.TestCase):
    def test_valid_frames_and_decisions(self):
        import hashlib
        from unittest.mock import patch

        import mlx.core as mx
        import numpy as np

        from bench_ultra_warm import model

        root = Path(__file__).resolve().parent
        build = root / "build"
        self.assertEqual((build / "ultra_lanes.py").read_bytes(),
                         (root / "ultra_lanes.py").read_bytes())
        sec = 16000
        groups = [
            [320],
            [sec, sec + 160, 2 * sec],
            [25 * sec] * 7 + [320],
            [25 * sec, 26 * sec, 27 * sec, 28 * sec, 29 * sec, 30 * sec, 25 * sec, 31 * sec],
            [25 * sec - 1] + [26 * sec] * 7,
            [sec, sec + 160, 2 * sec],  # Short tail after caching positions.
        ]
        reference = {}
        for mode in ("0", "fp16"):
            with patch.dict(os.environ, FSCRIPT_ULTRA_WIDE=mode):
                engine = model("fp16_test", build, os.environ["FSCRIPT_TEST_FP16"])
            try:
                enc = engine.encoder
                self.assertFalse(enc.packed)
                self.assertEqual(enc.bands, mode == "fp16")
                self.assertEqual("qkv" in enc.blocks[0], mode == "0")
                rng = np.random.default_rng(617)
                for i, sizes in enumerate(groups):
                    with self.subTest(mode=mode, sizes=sizes):
                        cuts = [0, *np.cumsum(sizes).tolist()]
                        pcm = rng.normal(0, 0.05, cuts[-1]).astype(np.float32)
                        y, lengths = enc.encode(pcm, cuts)
                        mx.eval(y, lengths)
                        valid = np.arange(y.shape[1]) < np.asarray(lengths)[:, None]
                        frames = hashlib.sha256(np.asarray(y)[valid].tobytes()).hexdigest()
                        result = (frames, lengths.tolist(), engine.decode(y, lengths))
                        if mode == "0":
                            reference[i] = result
                        else:
                            self.assertEqual(frames, reference[i][0])
                            self.assertEqual(result[1:], reference[i][1:])
            finally:
                engine.close()
                del engine, enc
                mx.clear_cache()


if __name__ == "__main__":
    unittest.main()
