"""Check Q4 v2 initialization with the real worker, tokenizer and Metal decoder."""

import hashlib
import os
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent


@unittest.skipUnless(os.environ.get("FSCRIPT_TEST_Q4"), "set FSCRIPT_TEST_Q4 to Q4 v2")
class ParallelLoad(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import ultra_lanes

        cls.worker = ultra_lanes
        cls.weights = Path(os.environ["FSCRIPT_TEST_Q4"])
        cls.lib = ROOT / "build" / "ultra_lanes.py"
        if cls.lib.read_bytes() != Path(ultra_lanes.__file__).read_bytes():
            raise RuntimeError("run ./build.sh first")

    def load(self, enabled):
        with (
            patch.dict(os.environ, FSCRIPT_ULTRA_PARALLEL_LOAD=str(int(enabled))),
            patch.object(self.worker, "__file__", str(self.lib)),
        ):
            return self.worker.Ultra(self.weights, 8)

    def test_parameters_and_decisions(self):
        import mlx.core as mx
        import numpy as np

        starts = []
        actual = self.worker.Ultra._load_decoder

        def check(model, params, lanes):
            starts.append(
                (
                    threading.current_thread(),
                    [hashlib.sha256(a).hexdigest() for a in params],
                )
            )
            actual(model, params, lanes)

        rng = np.random.default_rng(17)
        audio = rng.normal(0, 0.04, 32000).astype(np.float32)
        results = []
        for parallel in (False, True):
            with patch.object(self.worker.Ultra, "_load_decoder", check):
                model = self.load(parallel)
            try:
                encoded, lengths = model.encoder.encode(audio, [0, 13000, 32000])
                mx.eval(encoded, lengths)
                rows, calls = model.decode(encoded, lengths)
                results.append(
                    (
                        np.asarray(encoded).tobytes(),
                        lengths.tolist(),
                        rows,
                        calls,
                        [model.words(r, 2) for r in rows],
                    )
                )
            finally:
                model.close()
        self.assertEqual(len(starts), 2)
        self.assertIs(starts[0][0], threading.current_thread())
        self.assertIsNot(starts[1][0], threading.current_thread())
        self.assertFalse(starts[1][0].is_alive())
        self.assertEqual(len(starts[0][1]), 9)
        self.assertEqual(starts[0][1], starts[1][1])
        self.assertEqual(results[0], results[1])

    def test_failed_startup(self):
        for component in ("Encoder", "_load_tokenizer", "_load_decoder"):
            with self.subTest(component=component):
                closes = []
                actual = self.worker.Ultra._load_decoder

                def watch(model, params, lanes, actual=actual, closes=closes):
                    actual(model, params, lanes)
                    closes.append(model.close)

                with (
                    patch.object(self.worker.Ultra, "_load_decoder", watch),
                    patch.object(
                        self.worker if component == "Encoder" else self.worker.Ultra,
                        component,
                        side_effect=ValueError("startup failed"),
                    ),
                    self.assertRaisesRegex(ValueError, "startup failed"),
                ):
                    self.load(True)
                self.assertEqual(len(closes), int(component != "_load_decoder"))
                self.assertFalse(any(close.alive for close in closes))
