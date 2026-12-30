"""Local Parakeet Ultra encoder and shared-weight Metal TDT decoder."""

import contextlib
import ctypes as ct
import itertools
import json
import math
import os
import sys
import time
import unicodedata
import wave
import weakref
from pathlib import Path

import mlx.core as mx
import numpy as np
from tokenizers import Tokenizer


def mel_bank():
    # 128 area-normalized Slaney bands at 16 kHz, 512-point transform.
    unit = np.log(6.4) / 27
    m = np.linspace(0, 15 + np.log(8) / unit, 130)
    edges = np.where(m < 15, m * (200 / 3), 1000 * np.exp((m - 15) * unit))
    offsets = np.linspace(0, 8000, 257)[:, None] - edges
    slopes = np.diff(edges)
    bands = np.minimum(offsets[:, :-2] / slopes[:-1], -offsets[:, 2:] / slopes[1:])
    return mx.array(np.maximum(bands, 0) * 2 / (edges[2:] - edges[:-2]), mx.float32)


def silu(x):
    return x * mx.sigmoid(x)


# Each thread computes four adjacent channels of a stride-four output.
# A three-cell zero border covers the 7x7 receptive field of two 3x3
# stride-two convolutions. Channel expansion stays in registers.
_FRONT = """
    int c = 4 * thread_position_in_grid.x;
    int n = thread_position_in_grid.z;
    int t = thread_position_in_grid.y / 32;
    int f = thread_position_in_grid.y % 32;
    int height = mel_shape[1] - 6;
    int dest = ((n * ((height + 3) / 4) + t) * 32 + f) * 256 + c;
    if (t >= (lens[n] + 3) / 4) {
        *(device half4*)(out + dest) = half4(0);
        return;
    }
    half4 bias = *(device const half4*)(bias0 + c);
    float4 filters[9];
    #pragma unroll
    for (int i = 0; i < 9; i++)
        filters[i] = float4(*(device const half4*)(w0 + i * 256 + c));

    float4 acc(0.0f);
    #pragma unroll
    for (int jy = 0; jy < 3; jy++) {
        int y = 2 * t + jy - 1;
        #pragma unroll
        for (int jx = 0; jx < 3; jx++) {
            int x = 2 * f + jx - 1;
            // The mask applies after the first bias and before depthwise convolution.
            if (y < 0 || y >= (lens[n] + 1) / 2 || x < 0 || x >= 64) continue;
            float4 v(0.0f);
            #pragma unroll
            for (int dy = 0; dy < 3; dy++) {
                int row = (n * (height + 6) + 2 * y + dy + 2) * 134;
                #pragma unroll
                for (int dx = 0; dx < 3; dx++) {
                    float sample = float(mel[row + 2 * x + dx + 2]);
                    v = fma(sample, filters[dy * 3 + dx], v);
                }
            }
            // Match MLX's FP16 rounding at both the bias and the depthwise product.
            half4 act = max(half4(v) + bias, half4(0.0h));
            half4 kernel_weight = *(device const half4*)(w2 + (jy * 3 + jx) * 256 + c);
            acc += float4(act * kernel_weight);
        }
    }
    *(device half4*)(out + dest) = half4(acc) + *(device const half4*)(bias2 + c);
"""


def front_parameters(weights):
    params = []
    for layer in (0, 2):
        prefix = f"encoder.subsampling.layers.{layer}."
        w, b = weights[prefix + "weight"], weights[prefix + "bias"]
        if (
            w.shape != (256, 1, 3, 3)
            or b.shape != (256,)
            or w.dtype != mx.float16
            or b.dtype != mx.float16
        ):
            raise ValueError("incompatible Ultra subsampling weights")
        params.extend([mx.contiguous(w.reshape(256, 9).T), b])
    return params


def front_kernel():
    return mx.fast.metal_kernel(
        name="ultra_subsample",
        input_names=["mel", "lens", "w0", "bias0", "w2", "bias2"],
        output_names=["out"],
        source=_FRONT,
    )


def subsample(kernel, params, x, lengths):
    batch, height, bins = x.shape
    if (
        bins != 128
        or lengths.shape != (batch,)
        or lengths.dtype != mx.int32
        or x.dtype != mx.float16
    ):
        raise ValueError("incompatible Ultra subsampling inputs")
    rows = (height + 3) // 4
    return kernel(
        inputs=[mx.pad(x, ((0, 0), (3, 3), (3, 3))), lengths, *params],
        grid=(64, 32 * rows, batch),
        threadgroup=(64, 4, 1),
        output_shapes=[(batch, rows, 32, 256)],
        output_dtypes=[mx.float16],
    )[0]


def mapped_weights(path):
    """Share one private file mapping with Metal for Ultra weights."""
    types = {"F16": mx.float16, "F32": mx.float32, "U32": mx.uint32, "I64": mx.int64}
    with path.open("rb") as stream:
        size = int.from_bytes(stream.read(8), "little")
        if not 0 < size <= 2**20:
            raise ValueError("invalid packed Ultra header size")
        header = json.loads(stream.read(size))
        data = np.memmap(stream, mode="c", dtype=np.uint8)
    if not isinstance(header, dict):
        raise TypeError("invalid packed Ultra header")
    raw = mx.from_dlpack(data, copy=False)
    start = 8 + size
    weights = {}
    spans = []
    for name, item in header.items():
        if name == "__metadata__":
            continue
        dtype = types[item["dtype"]]
        shape = item["shape"]
        a, b = item["data_offsets"]
        if (
            type(a) is not int
            or type(b) is not int
            or not 0 <= a < b <= raw.size - start
            or (start + a) % dtype.size
            or len(shape) > 4
            or not all(type(d) is int and 0 < d <= 65536 for d in shape)
            or math.prod(shape) * dtype.size != b - a
        ):
            raise ValueError(f"invalid packed Ultra tensor {name}")
        spans.append((a, b))
        weights[name] = raw[start + a : start + b].view(dtype).reshape(shape)
    offset = 0
    for a, b in sorted(spans):
        if a != offset:
            raise ValueError("invalid packed Ultra tensor offsets")
        offset = b
    if start + offset != raw.size:
        raise ValueError("invalid packed Ultra file size")
    return weights


def band_kernel():
    # Each of four query bands has its own slice of relative offsets.
    return mx.fast.metal_kernel(
        name="band_mask",
        input_names=["scores", "valid"],
        output_names=["mask"],
        source="""
        const uint j = thread_position_in_grid.x;
        const uint i = thread_position_in_grid.y;
        const uint h = thread_position_in_grid.z;
        const uint t = valid_shape[1], width = scores_shape[3];
        const uint row = h * 4 * width + i;
        const uint offset = width - 1 - (i % width) + j;
        mask[(h * t + i) * t + j] = valid[(h / 8) * t + j]
            ? scores[row * (width + t - 1) + offset] * half(0.08838834764831845)
            : -INFINITY;
        """,
    )


def band_mask(queries, relative, valid, kernel):
    """Compute all t keys per query while skipping unused relative offsets."""
    b, t = valid.shape
    width = (t + 3) // 4
    pad = 4 * width - t
    if pad:
        queries = mx.pad(queries, ((0, 0), (0, 0), (0, pad), (0, 0)))
        relative = mx.pad(relative, ((pad, 0), (0, 0)))
    # Query i uses [t-1-i, 2*t-1-i). A band of consecutive queries
    # therefore needs t+width-1 offsets, starting earlier for later bands.
    windows = mx.as_strided(
        relative, (4, t + width - 1, 8, 128), (1024 * width, 1024, 128, 1)
    )
    scores = queries.reshape(b, 8, 4, width, 128) @ windows[::-1].transpose(2, 0, 3, 1)
    return kernel(
        inputs=[scores, valid],
        grid=(t, t, b * 8),
        threadgroup=(32, 8, 1),
        output_shapes=[(b, 8, t, t)],
        output_dtypes=[mx.float16],
    )[0]


def mask_kernel():
    # Score rows have 2*t-1 entries centered on t-1. The scale is 1/sqrt(128).
    return mx.fast.metal_kernel(
        name="relative_mask",
        input_names=["scores", "valid"],
        output_names=["mask"],
        source="""
        const uint j = thread_position_in_grid.x;
        const uint i = thread_position_in_grid.y;
        const uint h = thread_position_in_grid.z;
        const uint t = scores_shape[2];
        mask[(h * t + i) * t + j] = valid[(h / 8) * t + j]
            ? scores[(h * t + i) * (2 * t - 1) + t - 1 - i + j] * half(0.08838834764831845)
            : -INFINITY;
        """,
    )


def relative_mask(scores, valid, kernel):
    """Fuse the relative shift, scale and key padding into a single FP16 output."""
    b, heads, t, offsets = scores.shape
    if (
        heads != 8
        or not 1 <= t <= 388
        or offsets != 2 * t - 1
        or scores.dtype != mx.float16
        or valid.shape != (b, t)
        or valid.dtype != mx.bool_
    ):
        raise ValueError("invalid Ultra attention mask inputs")
    return kernel(
        inputs=[scores, valid],
        grid=(t, t, b * heads),
        threadgroup=(32, 8, 1),
        output_shapes=[(b, heads, t, t)],
        output_dtypes=[mx.float16],
    )[0]


def residual(x, y):
    return x + 0.5 * y


class FrameRows:
    """Keep valid frames in lane order between temporal operations."""

    def __init__(self, valid):
        # Only eight lanes of up to 388 flags. Build both maps once for
        # all 24 layers. Every nonempty lane starts with a valid frame.
        mask = np.asarray(valid)
        self.rows = mx.array(np.flatnonzero(mask).astype(np.int32))
        self.index = mx.array((np.cumsum(mask, dtype=np.int32) - 1).reshape(mask.shape))

    def pack(self, x):
        return x.reshape(-1, x.shape[-1])[self.rows]

    def expand(self, x):
        # Padding repeats the last valid row of the same lane. Attention
        # masks those keys and the convolution input zeros those rows.
        return x[self.index]


class Encoder:
    def __init__(self, weights, packed, precomputed, *, mapped_fp16=False):
        self.packed = packed
        schedule = os.environ.get("FSCRIPT_ULTRA_WIDE")
        self.compact = mapped_fp16 or (precomputed and schedule in ("compact", "bands"))
        self.wide = self.compact or (precomputed and schedule == "1")
        self.bands = mapped_fp16 or (precomputed and schedule == "bands")
        if self.wide:
            self.mask = band_kernel() if self.bands else mask_kernel()
            self.activation = mx.compile(silu, shapeless=True)
            self.residual = mx.compile(residual, shapeless=True)
        self.window = mx.array(np.pad(np.hanning(400), 56), mx.float32)
        self.bank = mel_bank()
        self.weights = {
            k: v
            for k, v in weights.items()
            if k.startswith(("encoder.subsampling.", "encoder_projector."))
        }
        self.front = front_kernel()
        self.params = front_parameters(weights)
        self.blocks = []
        for i in range(24):
            prefix = f"encoder.layers.{i}."
            block = {
                k[len(prefix) :]: v for k, v in weights.items() if k.startswith(prefix)
            }
            if not packed:
                # Keep mapped matrices as views. Joining all 24 layers at
                # load time would retain another 144 MiB of private weights.
                if not mapped_fp16:
                    block["qkv"] = mx.concatenate(
                        [block.pop(f"self_attn.{q}_proj.weight") for q in "qkv"]
                    )
                for name in (
                    "conv.pointwise_conv1.weight",
                    "conv.pointwise_conv2.weight",
                ):
                    block[name] = block[name][:, :, 0]
            self.blocks.append(block)
        self.position = None
        if precomputed:
            self.position = weights["position"]
            if self.position.shape != (24, 775, 1024):
                raise ValueError("invalid Ultra relative projection")
            mx.eval(self.position)
        else:
            matrices = [w.pop("self_attn.relative_k_proj.weight") for w in self.blocks]
            if mapped_fp16:
                # Retain the mapped views for exact short-batch projections.
                self.rel = matrices
            else:
                self.rel = mx.stack(matrices)
                mx.eval(self.rel)
        self.mapped_fp16 = mapped_fp16
        self.mapped = precomputed or mapped_fp16
        mx.eval(self.blocks, self.weights, self.params)

    def features(self, samples, cuts):
        sizes = np.diff(cuts)
        if not all(320 <= size <= 31 * 16000 for size in sizes):
            raise ValueError("expected 20 ms to 31 s of audio per Ultra lane")
        batch, width = len(sizes), int(max(sizes))
        staged = np.zeros((batch, width + 512), dtype=np.float32)
        for i, (a, b) in enumerate(itertools.pairwise(cuts)):
            staged[i, 256] = samples[a]
            staged[i, 257 : 256 + b - a] = (
                samples[a + 1 : b] - 0.97 * samples[a : b - 1]
            )
        count = width // 160 + 1
        frames = mx.as_strided(
            mx.array(staged), (batch, count, 512), (width + 512, 160, 1)
        )

        def mel(batch_frames):
            spectrum = mx.abs(mx.fft.rfft(batch_frames * self.window)) ** 2
            return mx.log(spectrum @ self.bank + 2**-24)

        if batch <= 4 or not self.mapped:
            logmel = mel(frames)
        else:
            first = mel(frames[:4])
            mx.eval(first)
            logmel = mx.concatenate([first, mel(frames[4:])])
        lengths = mx.array((sizes // 160).astype(np.int32))
        valid = (mx.arange(count)[None, :] < lengths[:, None])[:, :, None]
        n = lengths[:, None, None].astype(mx.float32)
        centered = (logmel - (logmel * valid).sum(1, keepdims=True) / n) * valid
        std = mx.sqrt(mx.square(centered).sum(1, keepdims=True) / (n - 1))
        return (centered / (std + 1e-5)).astype(mx.float16), lengths

    def encode(self, samples, cuts):
        x, lengths = self.features(samples, cuts)
        # Release FFT scratch before the first expansion. The decoder still
        # sees one complete batch, including any partial final group.
        if self.mapped:
            mx.eval(x, lengths)
        if x.shape[0] <= 4:
            return self.encode_features(x, lengths)
        # Short sequences and partial batches can select different FP16
        # reductions after grouping. Only join full batches with a normal
        # 25 s (or longer) lane. The centered STFT includes a final frame.
        if (
            self.wide
            and x.shape[0] == 8
            and x.shape[1] >= 25 * 100 + 1
            # Only the last CLI chunk can be shorter than 25 seconds.
            # Compacting very short batches can change FP16 reductions.
            and (
                not self.compact
                or all(
                    25 * 16000 <= b - a <= 30 * 16000
                    for a, b in itertools.pairwise(cuts[:-1])
                )
            )
        ):
            # Keep the large feature maps in groups of four. Once reduced to
            # encoder frames, all lanes share a single pass through each layer.
            left = self.stem(x[:4], lengths[:4])
            right = self.stem(x[4:], lengths[4:])
            merged = tuple(mx.concatenate(pair) for pair in zip(left, right))
            del left, right
            return self.project(*merged, wide=True)
        first = self.encode_features(x[:4], lengths[:4])
        mx.eval(*first)
        second = self.encode_features(x[4:], lengths[4:])
        return tuple(mx.concatenate(pair) for pair in zip(first, second))

    def encode_features(self, x, lengths):
        return self.project(*self.stem(x, lengths), wide=False)

    def stem(self, x, lengths):
        w = self.weights
        x = subsample(self.front, self.params, x, lengths)
        if self.mapped:
            mx.eval(x)
        lengths = (lengths + 3) // 4
        for i in (3, 5, 6):
            prefix = f"encoder.subsampling.layers.{i}."
            weight = w[prefix + "weight"].transpose(0, 2, 3, 1)
            bias = w[prefix + "bias"]
            if i in (3, 6):
                x = mx.maximum(x @ weight[:, 0, 0, :].T + bias, 0)
            else:
                x = mx.conv2d(x, weight, stride=2, padding=1, groups=256) + bias
                lengths = (lengths + 1) // 2
                valid = mx.arange(x.shape[1])[None, :] < lengths[:, None]
                x = x * valid[:, :, None, None]
        b, t = x.shape[:2]
        x = x.transpose(0, 1, 3, 2).reshape(b, t, -1)
        x = (
            x @ w["encoder.subsampling.linear.weight"].T
            + w["encoder.subsampling.linear.bias"]
        )
        # Release convolution scratch before the attention projections.
        if x.shape[0] == 4:
            mx.eval(x, valid, lengths)
        return x, valid, lengths

    def project_positions(self, t):
        phase = mx.arange(t - 1, -t, -1, dtype=mx.float32)[:, None] * mx.power(
            10000.0, -mx.arange(512) / 512
        )
        pos = mx.stack([mx.sin(phase), mx.cos(phase)], axis=-1).reshape(2 * t - 1, 1024)
        rel = mx.stack(self.rel) if self.mapped_fp16 else self.rel
        return pos.astype(mx.float16) @ rel.swapaxes(-1, -2)

    def project(self, x, valid, lengths, *, wide):
        w = self.weights
        t = x.shape[1]
        if self.mapped_fp16 and wide and self.position is None:
            # Only normal full batches reuse the longest relative table.
            # Short shapes can select a different floating-point reduction.
            self.position = self.project_positions(388)
            mx.eval(self.position)
        if self.position is None or (self.mapped_fp16 and not wide):
            relative = self.project_positions(t)
        else:
            # Offsets t-1 through 1-t are centered on zero at index 387.
            relative = self.position[:, 388 - t : 387 + t]
        rows = FrameRows(valid) if wide and self.compact else None
        if rows is not None:
            x = rows.pack(x)
        for i, block in enumerate(self.blocks):
            previous = x
            x = self.block(x, valid, relative[i], block, wide=wide, rows=rows)
            if wide:
                continue
            if self.mapped:
                # Build the next graph on the CPU while the GPU evaluates
                # the previous one. Submit only one workspace at a time.
                if i:
                    mx.eval(previous)
                mx.async_eval(x)
            elif (self.packed and i % 2 == 1) or (x.shape[0] > 1 and i % 4 == 3):
                mx.eval(x)
        x = x @ w["encoder_projector.weight"].T + w["encoder_projector.bias"]
        if rows is not None:
            x = mx.where(valid[:, :, None], rows.expand(x), 0)
        return x, lengths

    def block(self, x, valid, relative, w, *, wide, rows=None):
        # Queue one workspace at a time. Compact batches can pair each
        # feed-forward network with its adjacent temporal operation.
        pending = x if wide else None

        def submit(result, *, boundary=False):
            nonlocal pending
            if wide and (rows is None or boundary):
                mx.eval(pending)
                mx.async_eval(result)
                pending = result
            return result

        def linear(x, name):
            if not self.packed:
                return x @ w[name].T
            return mx.quantized_matmul(
                x,
                w[name],
                w[name + ".scales"],
                w[name + ".biases"],
                bits=4,
                group_size=64,
            )

        def norm(x, name):
            return mx.fast.layer_norm(
                x, w["norm_" + name + ".weight"], w["norm_" + name + ".bias"], 1e-5
            )

        def ff(x, name):
            activation = self.activation if wide else silu
            add = self.residual if wide else residual
            y = activation(linear(norm(x, name), name + ".linear1.weight"))
            return add(x, linear(y, name + ".linear2.weight"))

        x = submit(ff(x, "feed_forward1"))
        b, t = valid.shape
        normalized = norm(x, "self_att")
        if "qkv" in w:
            qkv = linear(normalized, "qkv")
        else:
            matrices = [w[f"self_attn.{q}_proj.weight"] for q in "qkv"]
            if wide:
                qkv = mx.concatenate([normalized @ m.T for m in matrices], axis=-1)
            else:
                # Short reductions can change bits when projected separately.
                # Materialize only the current layer for the original GEMM.
                qkv = normalized @ mx.concatenate(matrices).T
        del normalized
        if rows is not None:
            qkv = rows.expand(qkv)
        qkv = qkv.reshape(b, t, 3, 8, 128).transpose(2, 0, 3, 1, 4)
        q, k, v = (qkv[i] for i in range(3))
        queries = q + w["self_attn.bias_v"][:, None, :]
        if rows is not None and self.bands:
            mask = band_mask(queries, relative, valid, self.mask)
        else:
            rel = relative.reshape(2 * t - 1, 8, 128).transpose(1, 2, 0)
            scores = queries @ rel
            # For query i and key j, use relative position i-j.
            if wide:
                mask = relative_mask(scores, valid, self.mask)
            else:
                shifted = mx.as_strided(
                    scores,
                    (b, 8, t, t),
                    (8 * t * (2 * t - 1), t * (2 * t - 1), 2 * t - 2, 1),
                    t - 1,
                )
                mask = mx.where(
                    valid[:, None, None, :], shifted * (128**-0.5), -float("inf")
                )
            del rel, scores
        del queries
        y = mx.fast.scaled_dot_product_attention(
            q + w["self_attn.bias_u"][:, None, :], k, v, scale=128**-0.5, mask=mask
        )
        y = y.transpose(0, 2, 1, 3).reshape(b, t, -1)
        if rows is not None:
            y = rows.pack(y)
        x = submit(x + linear(y, "self_attn.o_proj.weight"), boundary=True)
        if rows is not None:
            del qkv, q, k, v, mask, y
        left, right = mx.split(
            linear(norm(x, "conv"), "conv.pointwise_conv1.weight"), 2, axis=-1
        )
        y = left * mx.sigmoid(right)
        if rows is not None:
            y = rows.expand(y)
        y = y * valid[:, :, None]
        y = mx.conv1d(
            y,
            w["conv.depthwise_conv.weight"].transpose(0, 2, 1),
            padding=4,
            groups=1024,
        )
        if rows is not None:
            y = rows.pack(y)
        y = (y - w["conv.norm.running_mean"]) * mx.rsqrt(
            w["conv.norm.running_var"] + 1e-5
        )
        activation = self.activation if wide else silu
        y = activation(y * w["conv.norm.weight"] + w["conv.norm.bias"])
        x = submit(x + linear(y, "conv.pointwise_conv2.weight"))
        return submit(norm(ff(x, "feed_forward2"), "out"), boundary=True)


class Ultra:
    def __init__(self, directory, lanes):
        root = Path(directory)
        c = json.loads((root / "config.json").read_text())
        if not 1 <= lanes <= 8 or not mx.metal.is_available():
            raise ValueError("Ultra requires Apple Metal and 1 to 8 lanes")
        if (
            c["durations"] != list(range(5))
            or c["blank_token_id"] != 8192
            or c["vocab_size"] != 8193
            or c["num_decoder_layers"] != 2
            or c["max_symbols_per_step"] != 10
            or c["decoder_hidden_size"] != 640
            or c["encoder_config"]["num_hidden_layers"] != 24
            or c["encoder_config"]["subsampling_factor"] != 8
        ):
            raise ValueError("incompatible Parakeet Ultra config")
        layout = c.get("fscript_format")
        if layout not in (None, "ultra-q4-v1", "ultra-q4-v2"):
            raise ValueError("unsupported Ultra weight format")
        packed = layout is not None
        precomputed = layout == "ultra-q4-v2"
        mapped_fp16 = not packed and os.environ.get("FSCRIPT_ULTRA_WIDE") == "fp16"
        # Each new sequence length can leave different buffer sizes in
        # MLX's process-wide allocator. This CLI worker owns its runtime.
        self.cache_limit = {
            None: 96 if mapped_fp16 else 128,
            "ultra-q4-v1": 48,
            "ultra-q4-v2": 32,
        }[layout] * 1024**2
        mx.set_cache_limit(self.cache_limit)
        self.lanes = lanes
        parallel = precomputed and os.environ.get("FSCRIPT_ULTRA_PARALLEL_LOAD") == "1"
        if not parallel:
            self._load_tokenizer(root)
        path = root / "model.safetensors"
        source = mapped_weights(path) if precomputed or mapped_fp16 else mx.load(str(path))
        w = {
            k: v if packed and v.dtype == mx.uint32 else v.astype(mx.float16)
            for k, v in source.items()
        }
        if "vad_head.out.weight" not in w:
            raise ValueError("expected Ultra model weights")
        if parallel:
            from concurrent.futures import ThreadPoolExecutor

            # Keep MLX on this thread. Only the native decoder and tokenizer
            # start in the background, sharing no mutable encoder state.
            with mx.stream(mx.cpu):
                decoder = {
                    k: v.astype(mx.float16)
                    for k, v in source.items()
                    if k.startswith(("decoder.", "joint."))
                }
                parameters = self._decoder_parameters(decoder)
            try:
                with ThreadPoolExecutor(max_workers=1) as pool:
                    task = pool.submit(self._load_decoder, parameters, lanes)
                    tokenizer = pool.submit(self._load_tokenizer, root)
                    self.encoder = Encoder(w, packed, precomputed)
                    task.result()
                    tokenizer.result()
            except BaseException:
                # The pool has joined. Release any successful native allocation
                # even if the encoder or tokenizer failed and retains a traceback.
                if hasattr(self, "close"):
                    self.close()
                raise
        else:
            self.encoder = Encoder(w, packed, precomputed, mapped_fp16=mapped_fp16)
            self._load_decoder(self._decoder_parameters(w), lanes)

    def _load_tokenizer(self, root):
        self.tokenizer = Tokenizer.from_file(str(root / "tokenizer.json"))
        if (
            self.tokenizer.token_to_id("<blank>") != 8192
            or self.tokenizer.token_to_id("<pad>") != 2
        ):
            raise ValueError("incompatible Ultra tokenizer")

    @staticmethod
    def _decoder_parameters(w):
        parameters = []

        def add(x, shape):
            if x.shape != shape:
                raise ValueError("incompatible Ultra decoder matrix")
            parameters.append(np.ascontiguousarray(x, dtype=np.float16))

        add(w["decoder.embedding.weight"], (8193, 640))
        for i in range(2):

            def parts(name, i=i):
                return [w[f"decoder.lstm.{name}_{part}_l{i}"] for part in ("ih", "hh")]

            add(mx.concatenate(parts("weight"), axis=1), (2560, 1280))
            add(sum(parts("bias")), (2560,))
        for name, rows in (("decoder.decoder_projector", 640), ("joint.head", 8198)):
            add(w[name + ".weight"], (rows, 640))
            add(w[name + ".bias"], (rows,))
        return parameters

    def _load_decoder(self, parameters, lanes):
        path = Path(__file__)
        gpu = ct.CDLL(str(path.parent / "lib" / "libultra.dylib"))
        ptr, uint = ct.c_void_p, ct.c_uint
        gpu.ultra_create.argtypes = [uint, ct.c_char_p, ct.POINTER(ptr)]
        gpu.ultra_create.restype = ptr
        gpu.ultra_free.argtypes = [ptr]
        gpu.ultra_free.restype = None
        gpu.ultra_decode.argtypes = [ptr, ptr, uint, uint, ptr, ptr, ptr]
        gpu.ultra_decode.restype = ct.c_int
        weights = (ptr * len(parameters))(*(a.ctypes.data for a in parameters))
        self.handle = gpu.ultra_create(
            lanes, path.with_name("ultra.metal").read_bytes(), weights
        )
        if not self.handle:
            raise RuntimeError("cannot initialize Ultra decoder")
        self.gpu = gpu
        self.close = weakref.finalize(self, gpu.ultra_free, self.handle)

    def decode(self, encoded, lengths):
        x = np.ascontiguousarray(encoded, dtype=np.float16)
        limits = np.ascontiguousarray(lengths, dtype=np.uint32)
        b, t, h = x.shape
        if (
            not self.close.alive
            or not 1 <= b <= self.lanes
            or not 1 <= t <= 388
            or h != 640
            or limits.shape != (b,)
        ):
            raise ValueError("invalid Ultra encoder output")
        if not np.isfinite(x).all():
            raise ValueError("non-finite Ultra encoder output")
        trace = np.empty((b, 10 * t, 2), dtype=np.uint32)
        counts = np.empty(b, dtype=np.uint32)
        calls = self.gpu.ultra_decode(
            self.handle,
            x.ctypes.data,
            b,
            t,
            limits.ctypes.data,
            trace.ctypes.data,
            counts.ctypes.data,
        )
        if calls < 0:
            raise RuntimeError("Ultra Metal decode failed")
        return [row[:size].tolist() for row, size in zip(trace, counts)], calls

    def words(self, row, duration):
        # SentencePiece boundaries and cumulative TDT durations in 80 ms frames.
        words, ids = [], []
        frame = start = end = 0

        def flush():
            if ids:
                text = self.tokenizer.decode(ids, skip_special_tokens=True).strip()
                if text:
                    words.append(
                        {
                            "text": text,
                            "start_s": min(duration, start * 0.08),
                            "end_s": min(duration, end * 0.08),
                        }
                    )
                ids.clear()

        for token, step in row:
            before = frame
            frame += step
            if token in (8192, 2):
                continue
            raw = self.tokenizer.id_to_token(token) or ""
            if raw.startswith("▁"):
                flush()
            if not ids:
                piece = self.tokenizer.decode([token], skip_special_tokens=True)
                if piece.strip() and all(
                    unicodedata.category(c).startswith("P") for c in piece.strip()
                ):
                    if words:
                        words[-1]["text"] += piece
                        words[-1]["end_s"] = min(duration, frame * 0.08)
                    continue
                start = before
            ids.append(token)
            end = frame
        flush()
        return words

    def transcribe(self, path, cuts):
        with wave.open(path) as f:
            if f.getparams()[:3] != (1, 2, 16000):
                raise ValueError("expected signed 16 kHz mono PCM")
            samples = (
                np.frombuffer(f.readframes(f.getnframes()), "<i2").astype(np.float32)
                / 32768
            )
        if (
            not 2 <= len(cuts) <= self.lanes + 1
            or cuts[0] != 0
            or cuts[-1] != len(samples)
            or any(type(k) is not int for k in cuts)
        ):
            raise ValueError("invalid Ultra sample offsets")
        start = time.perf_counter()
        e, lengths = self.encoder.encode(samples, cuts)
        mx.eval(e, lengths)
        middle = time.perf_counter()
        decisions, calls = self.decode(e, lengths)
        end = time.perf_counter()
        words = [
            self.words(row, (b - a) / 16000)
            for row, a, b in zip(decisions, cuts, cuts[1:])
        ]
        return {
            "words": words,
            "lane_steps": list(map(len, decisions)),
            "joint_calls": calls,
            "encoder_seconds": middle - start,
            "decoder_seconds": end - middle,
        }


def main():
    repo, revision, local, lanes = sys.argv[1:]
    if repo != "moondream/parakeet-ultra":
        raise ValueError("expected Parakeet Ultra")
    protocol = sys.stdout

    def send(msg):
        print(
            json.dumps(msg, ensure_ascii=False, allow_nan=False),
            file=protocol,
            flush=True,
        )

    with contextlib.redirect_stdout(sys.stderr):
        if local:
            directory = str(Path(local).resolve())
        else:
            from huggingface_hub import snapshot_download

            files = ["config.json", "tokenizer.json", "model.safetensors"]
            try:
                from huggingface_hub.errors import LocalEntryNotFoundError

                directory = snapshot_download(
                    repo, revision=revision, allow_patterns=files, local_files_only=True
                )
                missing = any(not (Path(directory) / f).is_file() for f in files)
            except LocalEntryNotFoundError:
                missing = True
            if missing:
                directory = snapshot_download(
                    repo, revision=revision, allow_patterns=files
                )
        started = time.perf_counter()
        model = Ultra(directory, int(lanes))
        send(
            {
                "ready": True,
                "model_dir": directory,
                "device": "metal",
                "load_seconds": time.perf_counter() - started,
            }
        )
        for line in sys.stdin:
            request = json.loads(line)
            send(model.transcribe(request["audio_path"], request["cuts"]))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(json.dumps({"error": str(exc)}), flush=True)
        raise
