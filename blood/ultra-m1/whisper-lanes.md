# Why Whisper.blood wins on this M1

On the same M1 and TED WAV, changing base.en from one lane to eight reduced median decoder time by **10.47 s**. The encoder took 0.29 s longer. With one lane, Whisper took 18.46 s. With eight it took 8.32 s. This is enough to cross the 13.20 s [Ultra FP16 median](paired.md) from a separate session. The change also cost about 144 MiB and one additional word edit. It does not isolate the programming language.

## Same weights and engine

[Eight fresh CLI launches](whisper-lanes.jsonl) on a 16 GiB Apple M1 with macOS 26.2, [b0255c8](https://github.com/brenorb/fast-transcript/commit/b0255c85df72203900f8db7a27ffa6f6ed373c6b), 2026-12-30 07:18–07:20 UTC−03:00. Four rounds alternated 1 then 8 and 8 then 1. The cuts and available context also change with lane count. Text and timed segments repeated exactly within each configuration. No window emitted a token limit warning.

| Lanes | Wall s (range) | Speed | Encode s | Decode s | Peak MiB | Edits / 3,106 | WER |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 18.459 (18.427–18.671) | 61.7× | 3.461 | 14.555 | 431.6 | 317 | 10.21% |
| 8 | 8.322 (8.275–8.401) | 136.9× | 3.756 | 4.085 | 575.4 | 318 | 10.24% |

Each column is an independent median. Encoding includes preparation of the cross-attention cache, excluding the mel transform. The wall clock and sampled process-tree peak include the CLI and helper. The [historical two-minute Portuguese comparison](../../README.md#2-minute-lecture-clip) measured ONNX Parakeet against MLX large-v3-turbo and a large-v3 CPU path. It used peak RSS. These new results use an English-only model on a different recording, runtime, memory metric and decoding policy. No direct speedup factor across those studies is justified.

## What transfers to Ultra

The [upstream source](https://github.com/Heman10x-NGU/whisper.blood/tree/504c2b633eeab9fbd8d55aac74b3d63343b93179/src) matches the pinned helper. [Lane scheduling](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/lanes.blood#L100-L136) encodes one window per live lane in sequence. The [greedy decoder](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/decoder.blood#L200-L241) groups unfinished rows and indexes their own KV caches. The [encoder](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/encoder.blood) reuses fixed scratch buffers, and its [Metal matrix kernel](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/kernels/matmul_enc.metal) can apply bias and GELU in the output store. [Model loading](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/model.blood#L240-L315) maps the file and copies tensors into an aligned buffer.

Ultra already shares decoder weights across lanes and [submits 16 steps at once](../ultra.mm). Even removing its entire 0.66 s decoder would leave FP16 behind base.en on the M1. Its [encoder](encoder.md) has 24 blocks of width 1,024 against six layers of width 512 for base.en. The practical targets are reducing live scratch space, reusing relative projections and skipping padded feed-forward rows. Ultra uses SiLU and relative attention. Substituting Whisper's activation or dropping relative positions would change the model.

## Reproduction

Use the [M1 inputs and build](README.md#repeat-with-the-new-q4-schedules-on-the-same-m1) at the measured revision. Warm base.en on JFK with eight lanes. For each lane count in `1 8 8 1 1 8 8 1`, call [trial](../bench_ultra.py) with the same TED WAV, `whisper-base.en`, no model directory override, 1139.11 seconds, no fixed cuts and [the footprint wrapper](../bench_footprint.c) with a fresh stats path. Score with [the shared normalizer](../bench_lanes.py) against the TED manifest. Builds and scoring are outside the timer.
