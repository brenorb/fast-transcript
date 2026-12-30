"""Compile six groups of four Conformer blocks for the isolated Core ML probe."""

import argparse
import subprocess
import tempfile
from pathlib import Path

import coremltools as ct
import numpy as np
from coremltools.converters.mil import Builder as mb
from coremltools.converters.mil.mil import types

b, t = 4, 376


def create(source, first, target):
    W = {}

    def norm(x, k):
        return mb.layer_norm(
            x=x,
            axes=[-1],
            gamma=W["norm_" + k + ".weight"],
            beta=W["norm_" + k + ".bias"],
            epsilon=np.float16(1e-5),
        )

    def silu(x):
        return mb.mul(x=x, y=mb.sigmoid(x=x))

    def linear(x, k):
        return mb.linear(x=x, weight=W[k])

    def ff(x, k):
        y = linear(norm(x, k), k + ".linear1.weight")
        y = linear(silu(y), k + ".linear2.weight")
        return mb.add(x=x, y=mb.mul(x=y, y=np.float16(0.5)))

    @mb.program(
        input_specs=[
            mb.TensorSpec(shape=(b, t, 1024), dtype=types.fp16),
            mb.TensorSpec(shape=(b, 1, 1, t), dtype=types.fp16),
        ],
        opset_version=ct.target.macOS15,
    )
    def prog(x, valid):
        # Keep temporal convolution within its lane. The attention shift is
        # a left pad, a one-row slice and a reshape with a shorter stride.
        for i in range(first, first + 4):
            W.clear()
            W.update(dict(np.load(source / f"block-{i}.npz")))
            R = W.pop("pos").reshape(2 * t - 1, 8, 128).transpose(1, 2, 0)
            x = ff(x, "feed_forward1")
            a = linear(norm(x, "self_att"), "qkv")
            a = mb.transpose(
                x=mb.reshape(x=a, shape=[b, t, 3, 8, 128]), perm=[2, 0, 3, 1, 4]
            )
            q, k, v = [
                mb.squeeze(x=z, axes=[0]) for z in mb.split(x=a, axis=0, num_splits=3)
            ]
            rel = mb.matmul(x=mb.add(x=q, y=W["self_attn.bias_v"][:, None, :]), y=R)
            pad = mb.pad(x=rel, pad=[1, 0])
            cols = mb.reshape(x=pad, shape=[b, 8, 2 * t * t])
            shifted = mb.slice_by_index(x=cols, begin=[0, 0, t], end=[b, 8, 2 * t * t])
            shifted = mb.reshape(x=shifted, shape=[b, 8, t, 2 * t - 1])
            shifted = mb.slice_by_index(x=shifted, begin=[0, 0, 0, 0], end=[b, 8, t, t])
            bias = mb.mul(x=shifted, y=np.float16(128**-0.5))
            blocked = mb.mul(x=mb.sub(x=np.float16(1), y=valid), y=np.float16(-65504))
            attn = mb.scaled_dot_product_attention(
                query=mb.add(x=q, y=W["self_attn.bias_u"][:, None, :]),
                key=k,
                value=v,
                attn_mask=mb.add(x=bias, y=blocked),
            )
            y = mb.reshape(
                x=mb.transpose(x=attn, perm=[0, 2, 1, 3]), shape=[b, t, 1024]
            )
            x = mb.add(x=x, y=linear(y, "self_attn.o_proj.weight"))
            left, right = mb.split(
                x=linear(norm(x, "conv"), "conv.pointwise_conv1.weight"),
                axis=-1,
                num_splits=2,
            )
            y = mb.transpose(x=mb.mul(x=left, y=mb.sigmoid(x=right)), perm=[0, 2, 1])
            y = mb.mul(x=y, y=mb.squeeze(x=valid, axes=[2]))
            y = mb.conv(
                x=y,
                weight=W["conv.depthwise_conv.weight"],
                groups=1024,
                pad_type="same",
            )
            y = mb.batch_norm(
                x=y,
                mean=W["conv.norm.running_mean"],
                variance=W["conv.norm.running_var"],
                gamma=W["conv.norm.weight"],
                beta=W["conv.norm.bias"],
                epsilon=np.float16(1e-5),
            )
            y = mb.transpose(x=silu(y), perm=[0, 2, 1])
            x = mb.add(x=x, y=linear(y, "conv.pointwise_conv2.weight"))
            x = norm(ff(x, "feed_forward2"), "out")
        return mb.identity(x=x, name="features")

    model = ct.convert(
        prog,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.macOS15,
        compute_precision=ct.precision.FLOAT16,
        skip_model_load=True,
    )
    model.save(str(target))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("dest", type=Path)
    args = parser.parse_args()
    args.dest.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as folder:
        for i in range(0, 24, 4):
            target = Path(folder) / f"linear-4-{i}.mlpackage"
            create(args.source, i, target)
            subprocess.run(
                ["xcrun", "coremlcompiler", "compile", target, args.dest], check=True
            )
    (args.dest / "source.sha256").write_text(
        (args.source / "source.sha256").read_text()
    )


if __name__ == "__main__":
    main()
