# From fscript 0.1.0 to Ultra Q4 on Apple M5 Max

The [first fscript release source](https://github.com/brenorb/fast-transcript/commit/16e21bcd7e17ae7c02529cb3c5a800bbb06583b4) took a median 64.40 s to transcribe the Portuguese lecture. The [Blood build](https://github.com/brenorb/fast-transcript/commit/5409536d103d33b971d964fa67896d07b0b0e77d) with experimental four-band Q4 took 3.50 s. The ratio of median times is **18.4×**. Median peak physical footprint declined by **83%**. This compares two complete implementations. The model, hardware backend, segmentation and output format details all changed. The timings cannot isolate a language or batching speedup.

[Eight fresh CLI launches](history.jsonl) on Apple M5 Max, 128 GiB, macOS 27.0.1, 2026-12-30 UTC−03:00. The two binaries ran serially in alternating order. Each had an untimed JFK warmup. Elapsed time includes the sampler, startup, cached weights, audio handling, inference, JSON output and process teardown. Build and scoring are excluded. Peak is the highest sampled simultaneous physical footprint of the process tree per launch. Short peaks may be missed and some GPU allocations are excluded.

| Round | First | v0.1.0 s | Ultra Q4 s | v0.1.0 MiB | Ultra Q4 MiB |
| --- | --- | ---: | ---: | ---: | ---: |
| 1 | v0.1.0 | 49.748 | 2.138 | 3711.7 | 628.0 |
| 2 | Ultra | 56.203 | 2.128 | 3607.7 | 623.3 |
| 3 | v0.1.0 | 72.600 | 4.860 | 3597.1 | 621.7 |
| 4 | Ultra | 79.249 | 5.026 | 3714.8 | 626.8 |
| Median | | 64.402 | 3.499 | 3659.7 | 625.0 |

Both commands slowed down in the last two rounds. System load and power mode were not captured. All rounds are included. The [separate 68-run session](paired.md) used the same M5 Max, Ultra build and audio. It measured 3.64 s with the same Q4 settings. Use that session for the English TED comparison with Whisper.blood.

## What changed

Both versions received the exact same [Cozinha de Pedra](https://www.youtube.com/watch?v=QSdh8Gj0mEg) WAV recovered from YouTube, 1,787.58825 s, 16 kHz mono. The [historical README](../../README.md#release-version) measured a different Mac and the original WAV, about 47 ms shorter. No speedup here uses that M1 timing.

The original Rust CLI used Parakeet TDT v3 INT8 on CPU in 16 overlapping chunks. Ultra used Apple Metal, MLX and the packed Q4 v2 weights, eight lanes, nine batches and [four bands](../ultra-bands.md). The original wrote JSON to a local file and Ultra emitted JSON to stdout. Both processed the recording to the final sample. Each reproduced its own earlier text hash. The texts differ between versions and there is no reviewed reference for the full lecture. The Ultra segment hash also matched the separate M5 Max session.

## Reproduction

Use the two builds linked above in separate directories with local models. From the Blood directory, compile the sampler and run each command once per round, reversing the order on even rounds. Set OLD to the original executable, INT8 to the original ONNX directory, Q4 to the M5 Max Q4 v2 directory and LECTURE to the verified WAV. Warm both first with the JFK fixture. Use a fresh temporary directory for each pair. For timing, start a monotonic timer before spawning each sampler and stop when the process returns with captured stdout and stderr. Verify successful completion before using the result.

```sh
set -eu
export UV_OFFLINE=1 HF_HUB_OFFLINE=1 FSCRIPT_ULTRA_WIDE=bands FSCRIPT_ULTRA_PARALLEL_LOAD=0
unset FSCRIPT_PYTHON_BINARY
out=$(mktemp -d)
cc -O2 bench_footprint.c -o "$out/footprint"
"$out/footprint" "$out/old.json" "$OLD" "$LECTURE" "$out/transcript.json" \
  --model-dir "$INT8" --chunk-seconds 120 --chunk-overlap-seconds 2
"$out/footprint" "$out/ultra.json" build/fscript "$LECTURE" --model ultra \
  --json --quiet -D --stdout --model-dir "$Q4" --lanes 8
```
