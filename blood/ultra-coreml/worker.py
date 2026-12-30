"""Experimental worker, installed only in the disposable benchmark build."""

import ctypes as ct
import os
from pathlib import Path

import mlx.core as mx
import numpy as np
import stock


class HybridEncoder(stock.Encoder):
    def __init__(self, weights, packed, precomputed):
        super().__init__(weights, packed, precomputed)
        if self.position is None or self.wide:
            raise ValueError("expected stock Q4 v2")
        self.bridge = ct.CDLL(str(Path(__file__).with_name("bridge.dylib")))
        self.bridge.prepare.argtypes = [ct.c_char_p]
        self.bridge.project.argtypes = [ct.c_void_p] * 3
        if self.bridge.prepare(os.fsencode(os.environ["COREML_DIR"])):
            raise RuntimeError("Core ML model load failed")

    def project(self, x, valid, lengths, *, wide):
        # Match the dimensions of the converted graph. Partial groups and the
        # occasional long final cut still run on the original Q4 path.
        t = x.shape[1]
        if x.shape[0] != 4 or not 313 <= t <= 376:
            return super().project(x, valid, lengths, wide=wide)
        mx.eval(x, valid)
        inp = np.zeros((4, 376, 1024), dtype=np.float16)
        mask = np.zeros((4, 376), dtype=np.float16)
        inp[:, :t] = np.asarray(x)
        mask[:, :t] = np.asarray(valid)
        out = np.empty_like(inp)
        code = self.bridge.project(inp.ctypes.data, mask.ctypes.data, out.ctypes.data)
        if code:
            raise RuntimeError(f"Core ML prediction failed ({code})")
        w = self.weights
        y = mx.array(out[:, :t])
        return y @ w["encoder_projector.weight"].T + w[
            "encoder_projector.bias"
        ], lengths


if __name__ == "__main__":
    stock.Encoder = HybridEncoder
    stock.main()
