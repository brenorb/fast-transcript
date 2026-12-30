# Matched M5 Max encoder results

On the full 29:47.588 Portuguese lecture, passing eight rows together to the FP16 encoder saved 263 ms and cost 306 MiB of peak process footprint. Increasing the Q4 cache saved 438 ms and cost 115 MiB. Both remain isolated experiments. Every one of the 72 full CLI runs reproduced the [earlier M5 Max text and timestamped segments](../ultra-v2.jsonl) for its own precision. No model, scheduler or memory default changed.

## Missing Whisper encoder time

The [three helper-only runs](whisper.jsonl) put the M5 Max median at **1.230 s encoding** and 2.214 s decoding on the same 18:59 TED audio. All three matched the historical base.en text and segments, with no token limit warnings. Below are medians in seconds for the [same M1 probe](../ultra-m1/whisper.jsonl) and the isolated M5 Max build. Do not add the new encoder time to decoder or wall measurements from an earlier series. The helper includes cross-attention cache preparation in encoding and accounts for the mel transform separately.

| Device | Load | Encoder (range) | Decoder | Helper wall | WER |
| --- | ---: | ---: | ---: | ---: | ---: |
| Apple M1 | 0.085 | 3.771 (3.738–3.859) | 4.175 | 8.343 | 10.24% |
| Apple M5 Max | 0.075 | 1.230 (1.101–1.523) | 2.214 | 3.557 | 10.24% |

## Full CLI, six pairs per change and recording

[Raw trials](ab.jsonl) on macOS 27.0.1 with Blood 0.0.26, Python 3.12, MLX 0.33.0, eight lanes, local weights and no diarization. The [reproduction revision](https://github.com/brenorb/fast-transcript/commit/23ea3e4dd8e663dba57554cb3d1c6f5c3f2f0593) creates the same three worker hashes as the [M1 trials](../ultra-m1/ab.jsonl) from [1a7dfef](https://github.com/brenorb/fast-transcript/commit/1a7dfef8fb96a6a536a4e82e8cb0cea795602425). The candidate commit identifies the scripts and template. The base commit identifies the CLI source. FP16 batch8 changes only the split threshold. Q4 cache128 changes only the idle cache from 32 to 128 MiB. Both CLI controls use the 4 + 4 split. No parallel load or wide Q4 option was used.

Medians are independent. Times are seconds, including the wall range. Total wall covers sampling, startup, FFmpeg, model load, inference, JSON and shutdown. The outer timestamps also include validation. Builds, warmup, packing and scoring are excluded from wall. Peak sums simultaneous process-tree footprints, sampled every 2–3 ms. It may miss brief peaks or count shared pages multiple times. Wins compare the same precision and round. Matches count identical text and segment hashes. Host load varied. A short series cannot establish a universal speedup.

| Audio | Variant | Wall | Range | Speed | Load | Encoder | Decoder | Peak MiB | Wins | Matches | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Lecture | fp16 stock | 4.127 | 3.81–4.35 | 433.2× | 0.210 | 3.042 | 0.273 | 1992.9 | — | 6 | — |
| Lecture | fp16 batch8 | 3.864 | 3.61–4.14 | 462.7× | 0.226 | 2.666 | 0.352 | 2298.6 | 6/6 | 6 | — |
| Lecture | q4 stock | 4.762 | 4.33–4.87 | 375.4× | 0.213 | 3.744 | 0.304 | 594.3 | — | 6 | — |
| Lecture | q4 cache128 | 4.324 | 4.17–4.53 | 413.4× | 0.222 | 3.271 | 0.302 | 709.3 | 4/6 | 6 | — |
| TED | fp16 stock | 2.695 | 2.45–3.82 | 422.7× | 0.211 | 1.784 | 0.184 | 2000.8 | — | 6 | 9.79% |
| TED | fp16 batch8 | 2.437 | 2.29–3.02 | 467.4× | 0.196 | 1.581 | 0.225 | 2291.5 | 4/6 | 6 | 9.79% |
| TED | q4 stock | 2.990 | 2.91–3.26 | 381.0× | 0.195 | 2.137 | 0.193 | 581.2 | — | 6 | 9.18% |
| TED | q4 cache128 | 2.771 | 2.34–3.09 | 411.1× | 0.164 | 1.989 | 0.194 | 668.8 | 5/6 | 6 | 9.18% |
| PT 5 min | fp16 stock | 0.960 | 0.74–1.01 | 312.5× | 0.173 | 0.440 | 0.055 | 1908.1 | — | 6 | 4.05% |
| PT 5 min | fp16 batch8 | 0.880 | 0.62–0.99 | 341.1× | 0.167 | 0.369 | 0.053 | 2111.5 | 4/6 | 6 | 4.05% |
| PT 5 min | q4 stock | 0.969 | 0.86–1.31 | 309.8× | 0.158 | 0.523 | 0.051 | 523.0 | — | 6 | 3.85% |
| PT 5 min | q4 cache128 | 0.957 | 0.90–1.33 | 313.8× | 0.168 | 0.500 | 0.052 | 613.8 | 4/6 | 6 | 3.85% |

The lecture has no reviewed reference. On the reviewed 988-word clip the M5 Max kept 38 Q4 edits and 40 FP16 edits. The M1 had 37 and 41 respectively in its baseline. The chip-specific comparison is essential. The edited TED reference has 3,106 words. The precision choices produce different transcripts, so agreement is checked within each precision.

## Resident profile

[Stage timings](stages.jsonl) for the first 220.86 seconds of TED. Three paired trials after a warmup in each precision. The normal call and the instrumented call shared one resident model, with identical encoder bytes and decoder traces. Normal always ran first. Medians below use each stage group's fraction of the corresponding instrumented wall time. Percentages need not sum to 100%. The [M1 measurements](../ultra-m1/stages.jsonl) use the same stage names. Exact placement of the M1 barriers cannot be independently checked from the recorded rows alone.

| Device | Model | Normal s | Instrumented s | Both feed-forward | Attention | Convolution | Mel and subsampling | Relative |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| M1 | FP16 | 2.252 | 2.558 | 54.6% | 25.8% | 13.9% | 4.0% | 1.7% |
| M1 | Q4 | 2.567 | 2.920 | 54.2% | 28.7% | 13.6% | 3.3% | <0.1% |
| M5 Max | FP16 | 0.601 | 0.527 | 43.7% | 30.1% | 17.3% | 6.8% | 1.6% |
| M5 Max | Q4 | 0.482 | 0.616 | 43.4% | 35.4% | 15.9% | 5.2% | <0.1% |

The M5 Max FP16 instrumented median was lower than normal in this small sample. Synchronization changes scheduling, and system load can mask its cost. The feed-forward projections remain the largest group on both chips. A new kernel needs separate precision controls, uninstrumented full-file timings, the existing Portuguese checks and a bounded working set.

See the [runner and setup](README.md) and [integrity tests](../test_ultra_results.py).

## A projection change that passed the short test and failed the lecture

Keep the stock Q4 packer. In a separate M5 Max sensitivity test I changed only the precomputed position projection. The [six output checks](position.jsonl) used the same isolated build, recordings, eight lanes and decoder as the matched runs. Repeating all pairs in reverse order reproduced the same text and segment hashes. No timing claim follows from this test.

| Audio | Stock → CPU projection |
| --- | --- |
| Reviewed Portuguese | Identical text and segments, 38 edits against 988 words |
| Cozinha de Pedra | Two of 432 segments changed. One article disappeared at 04:53. At 11:07, “caldo de ossos” became “cal de ossos”. Timing stayed the same. |
| TED | Same text and 285 edits. One shared segment boundary moved from 98.71 s to 98.79 s. |

The full lecture lacks a reviewed reference. Its output drift is sufficient to reject this change under the Portuguese speed benchmark guard. The CPU projection differs from both stock [M1 and M5 Max projections](../../HANDOFF.md). This isolates sensitivity on the M5 Max only. It cannot explain differences between machines.

To reproduce with the [matched setup](README.md), copy [pack_ultra.py](../pack_ultra.py) into scratch. Replace the assignment to `weights["position"]` in that copy with the following block. Keep the phase calculation on the GPU and round the input to FP16 as usual.

```python
    positions = positions.astype(mx.float16)
    mx.eval(positions, rel)
    with mx.stream(mx.cpu):
        projection = positions.astype(mx.float32) @ rel.swapaxes(-1, -2).astype(mx.float32)
        weights["position"] = projection.astype(mx.float16)
        mx.eval(weights["position"])
```

Pack into a new directory. Verify with [ultra_fingerprint.py](../ultra_fingerprint.py) that the 1,041 other records match and the position SHA-256 is `e3da353cb0d6586cf4ba03826ad9c2784dc7e7eff12a2d9e49111e4a24228b4f`. Run the stock CLI for each audio and directory with `"$build/fscript" "$input" --model ultra --json --quiet -D --stdout --model-dir "$weights" --lanes 8`. Compare the UTF-8 text hash and the hash of Python's `json.dumps(doc["segments"], sort_keys=True).encode()` as in [bench_ultra.py](../bench_ultra.py).
