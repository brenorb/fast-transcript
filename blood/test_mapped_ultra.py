"""Tiny file checks for the Q4 reader. Run in the pinned MLX environment."""

import json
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


if __name__ == "__main__":
    unittest.main()
