"""Check the wide encoder against independent indexing and the original lane schedule."""

import os
import unittest
from importlib.util import find_spec
from pathlib import Path
from unittest.mock import patch


@unittest.skipUnless(find_spec("mlx"), "requires MLX on Apple silicon")
class WideEncoder(unittest.TestCase):
    def test_mask_offsets_and_padding(self):
        import mlx.core as mx
        import numpy as np

        from ultra_lanes import mask_kernel, relative_mask

        kernel = mask_kernel()
        rng = np.random.default_rng(12)
        for lanes, t in [(1, 1), (5, 7), (8, 32), (7, 33), (6, 91), (8, 388)]:
            with self.subTest(lanes=lanes, t=t):
                scores = rng.standard_normal(
                    (lanes, 8, t, 2 * t - 1), dtype=np.float32
                ).astype(np.float16)
                lengths = np.linspace(1, t, lanes, dtype=int)
                valid = np.arange(t)[None, :] < lengths[:, None]
                actual = relative_mask(mx.array(scores), mx.array(valid), kernel)
                # For each query q take t consecutive scores from t-1-q.
                expected = np.stack(
                    [scores[:, :, q, t - 1 - q : 2 * t - 1 - q] for q in range(t)],
                    axis=2,
                )
                expected *= np.float16(128**-0.5)
                expected = np.where(
                    valid[:, None, None, :], expected, np.float16(-np.inf)
                )
                np.testing.assert_array_equal(np.asarray(actual), expected)

    def test_band_mask(self):
        import mlx.core as mx
        import numpy as np

        from ultra_lanes import band_kernel, band_mask, mask_kernel, relative_mask

        old, new = mask_kernel(), band_kernel()
        rng = np.random.default_rng(175)
        for t in (313, 354, 375, 376, 388):
            with self.subTest(frames=t):
                q = mx.array(
                    rng.standard_normal((8, 8, t, 128), dtype=np.float32).astype(
                        np.float16
                    )
                )
                r = mx.array(
                    rng.standard_normal((2 * t - 1, 1024), dtype=np.float32).astype(
                        np.float16
                    )
                )
                valid = mx.array(
                    np.arange(t) < np.linspace(1, t, 8, dtype=int)[:, None]
                )
                full = q @ r.reshape(2 * t - 1, 8, 128).transpose(1, 2, 0)
                expected = relative_mask(full, valid, old)
                actual = band_mask(q, r, valid, new)
                np.testing.assert_array_equal(np.asarray(actual), np.asarray(expected))

    def test_invalid_mask(self):
        import mlx.core as mx

        from ultra_lanes import relative_mask

        for shape in ((2, 7, 3, 5), (2, 8, 3, 4), (2, 8, 389, 777), (3, 8, 3, 5)):
            with self.assertRaises(ValueError):
                relative_mask(
                    mx.zeros(shape, mx.float16), mx.ones((2, 3), mx.bool_), None
                )

    def test_frame_rows(self):
        import mlx.core as mx
        import numpy as np

        from ultra_lanes import FrameRows

        rng = np.random.default_rng(1903)
        for t in [1, 127, 313, 375, 388]:
            for _ in range(6):
                lengths = rng.integers(1, t + 1, size=8)
                lengths[0], lengths[-1] = t, 1
                valid = np.arange(t) < lengths[:, None]
                rows = FrameRows(mx.array(valid))
                # Distinct channel and time codes expose lane crossings.
                x = np.arange(8 * t * 3, dtype=np.int32).reshape(8, t, 3)
                compact = rows.pack(mx.array(x))
                np.testing.assert_array_equal(np.asarray(compact), x[valid])
                restored = np.asarray(rows.expand(compact))
                np.testing.assert_array_equal(restored[valid], x[valid])
                for i, last in enumerate(lengths):
                    self.assertTrue((restored[i, last:] == x[i, last - 1]).all())

    @unittest.skipUnless(
        os.getenv("FSCRIPT_TEST_Q4"), "set FSCRIPT_TEST_Q4 to the v2 directory"
    )
    def test_compact_encoder(self):
        for mode in ("compact", "bands"):
            with self.subTest(mode=mode):
                self.check_compact(mode)

    def check_compact(self, mode):
        import mlx.core as mx
        import numpy as np

        from bench_ultra_warm import model as load_model

        root = Path(__file__).resolve().parent
        build = root / "build"
        self.assertEqual(
            (build / "ultra_lanes.py").read_bytes(),
            (root / "ultra_lanes.py").read_bytes(),
            "run ./build.sh first",
        )
        with patch.dict(os.environ, FSCRIPT_ULTRA_WIDE=mode):
            model = load_model("compact_test", build, os.environ["FSCRIPT_TEST_Q4"])
        e = model.encoder
        self.assertTrue(e.wide and e.compact)
        self.assertEqual(e.bands, mode == "bands")
        rng = np.random.default_rng(2091)
        sec = 16000
        for sizes, expected in [
            ([25 * sec] * 7 + [320], True),
            ([30 * sec] * 7 + [31 * sec], True),
            (
                [
                    25 * sec,
                    26 * sec,
                    27 * sec,
                    28 * sec,
                    29 * sec,
                    30 * sec,
                    25 * sec + 160,
                    5600,
                ],
                True,
            ),
            ([25 * sec - 1] + [26 * sec] * 7, False),
            ([30 * sec + 1] + [25 * sec] * 7, False),
            ([31 * sec] + [3200] * 7, False),
            ([25 * sec] * 7, False),
        ]:
            with self.subTest(sizes=sizes):
                cuts = [0, *np.cumsum(sizes).tolist()]
                pcm = rng.normal(0, 0.05, cuts[-1]).astype(np.float32)
                outputs = []
                for enabled in (False, True):
                    e.wide = enabled
                    with patch.object(e, "mask", wraps=e.mask) as mask:
                        y, lengths = e.encode(pcm, cuts)
                        mx.eval(y, lengths)
                        self.assertEqual(
                            mask.call_count, 24 if expected and enabled else 0
                        )
                    valid = np.arange(y.shape[1]) < np.asarray(lengths)[:, None]
                    if expected and enabled:
                        self.assertFalse(np.any(np.asarray(y)[~valid]))
                    outputs.append(
                        (
                            np.asarray(y)[valid],
                            np.asarray(lengths),
                            model.decode(y, lengths),
                        )
                    )
                for i in (0, 1):
                    np.testing.assert_array_equal(outputs[0][i], outputs[1][i])
                self.assertEqual(outputs[0][2], outputs[1][2])

    @unittest.skipUnless(
        os.getenv("FSCRIPT_TEST_Q4"), "set FSCRIPT_TEST_Q4 to the v2 directory"
    )
    def test_real_encoder(self):
        import mlx.core as mx
        import numpy as np

        from bench_ultra_warm import model as load_model

        root = Path(__file__).resolve().parent
        build = root / "build"
        self.assertEqual(
            (build / "ultra_lanes.py").read_bytes(),
            (root / "ultra_lanes.py").read_bytes(),
            "run ./build.sh first",
        )

        with patch.dict(os.environ, FSCRIPT_ULTRA_WIDE="1"):
            model = load_model("wide_test", build, os.environ["FSCRIPT_TEST_Q4"])
        self.assertTrue(model.encoder.wide)
        rng = np.random.default_rng(42)
        for lanes, seconds in [
            (8, 31),
            (8, 25),
            (8, 2),
            (7, 27),
            (6, 27),
            (5, 27),
            (4, 2),
            (1, 2),
        ]:
            with self.subTest(lanes=lanes, seconds=seconds):
                sizes = rng.integers(6400, 24000, size=lanes)
                sizes[0] = seconds * 16000
                cuts = [0, *np.cumsum(sizes).tolist()]
                samples = rng.normal(0, 0.05, cuts[-1]).astype(np.float32)
                outputs = []
                for wide in (False, True):
                    model.encoder.wide = wide
                    with patch.object(
                        model.encoder, "mask", wraps=model.encoder.mask
                    ) as mask:
                        y, n = model.encoder.encode(samples, cuts)
                        mx.eval(y, n)
                        expected = 24 if wide and lanes == 8 and seconds >= 25 else 0
                        self.assertEqual(mask.call_count, expected)
                    outputs.append(
                        (np.asarray(y), np.asarray(n), model.decode(y, n)[0])
                    )
                for i in (0, 1):
                    np.testing.assert_array_equal(outputs[0][i], outputs[1][i])
                self.assertEqual(outputs[0][2], outputs[1][2])


if __name__ == "__main__":
    unittest.main()
