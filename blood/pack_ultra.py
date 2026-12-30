"""Create a separate local Ultra Q4 directory for the Blood lane worker."""

import argparse
import json
import shutil
import tempfile
from pathlib import Path

import mlx.core as mx


def pack(source, target):
    if target.exists():
        raise FileExistsError(target)
    config = json.loads((source / "config.json").read_text())
    if (
        "fscript_format" in config
        or config["encoder_config"]["num_hidden_layers"] != 24
    ):
        raise ValueError("expected the original Parakeet Ultra snapshot")
    weights = mx.load(str(source / "model.safetensors"))
    if "vad_head.out.weight" not in weights:
        raise ValueError("expected Parakeet Ultra weights")
    # Pack large projections only. Keep relative attention, normalization,
    # feature extraction and all recurrent weights at their original precision.
    for i in range(24):
        prefix = f"encoder.layers.{i}."
        weights[prefix + "qkv"] = mx.concatenate(
            [weights.pop(prefix + f"self_attn.{k}_proj.weight") for k in "qkv"]
        )
        for name in (
            "qkv",
            "self_attn.o_proj.weight",
            "feed_forward1.linear1.weight",
            "feed_forward1.linear2.weight",
            "feed_forward2.linear1.weight",
            "feed_forward2.linear2.weight",
            "conv.pointwise_conv1.weight",
            "conv.pointwise_conv2.weight",
        ):
            key = prefix + name
            matrix = weights[key]
            if name.startswith("conv."):
                matrix = mx.squeeze(matrix, axis=2)
            if matrix.ndim != 2 or matrix.dtype != mx.float16:
                raise ValueError(f"incompatible projection {key}")
            weights[key], weights[key + ".scales"], weights[key + ".biases"] = (
                mx.quantize(matrix, group_size=64, bits=4)
            )
    # The largest allowed lane has 388 encoder frames. Its relative
    # projection contains every offset needed by shorter inputs, in order.
    rel = mx.stack(
        [
            weights.pop(f"encoder.layers.{i}.self_attn.relative_k_proj.weight")
            for i in range(24)
        ]
    )
    phase = mx.arange(387, -388, -1, dtype=mx.float32)[:, None] * mx.power(
        10000.0, -mx.arange(512) / 512
    )
    positions = mx.stack([mx.sin(phase), mx.cos(phase)], axis=-1).reshape(775, 1024)
    weights["position"] = positions.astype(mx.float16) @ rel.swapaxes(-1, -2)
    config["fscript_format"] = "ultra-q4-v2"
    with tempfile.TemporaryDirectory(dir=target.parent) as temp:
        staging = Path(temp) / "packed"
        staging.mkdir()
        (staging / "config.json").write_text(json.dumps(config))
        shutil.copyfile(source / "tokenizer.json", staging / "tokenizer.json")
        mx.save_safetensors(str(staging / "model.safetensors"), weights)
        staging.rename(target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    args = parser.parse_args()
    pack(args.source, args.target)
