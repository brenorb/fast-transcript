# Ultra Metal and Whisper.blood on Apple M1

See the [mapped FP16 experiment](fp16.md) for memory and timing improvements on the same original weights.

See the [balanced M1 comparison](paired.md) for the latest six-model TED results, both Q4 experiments and the full lecture. The [one-lane versus eight-lane experiment](whisper-lanes.md) isolates where Whisper.blood saves time. The original series follows.

On the M1, Ultra FP16 transcribed the full Cozinha de Pedra lecture in **19.81 s (90.3× real time)**. Q4 v2 took 22.36 s and cut peak physical memory from 2,091 to 462 MiB. On TED, Whisper.blood base.en finished first on the M1 at **134.3×**, while Ultra FP16 had the fastest median on the M5 Max at **406.2×**. The two M5 Max timing ranges overlap.

The [M1 encoder investigation](encoder.md) breaks down the TED reversal and tests batching, cache limits and Q4 projections.

See the [six-round replay on both chips](matched/README.md) for the subsequent paired FP16 batch and Q4 cache experiments.

## Matched recordings

[40 M1 launches](trials.jsonl) on 2026-12-30, 01:35–01:45 UTC−03:00, at [1a7dfef](https://github.com/brenorb/fast-transcript/commit/1a7dfef8fb96a6a536a4e82e8cb0cea795602425). Each row records the full commit, commit date and trial timestamps. The [M5 Max reference](../ultra-v2.md) used the same inference code and converter through [3512c46](https://github.com/brenorb/fast-transcript/commit/3512c4693575cf3ed88a9fba849d294f1649887a). This series predates the later opt-in Q4 width and startup experiments.

| Audio | Model | M1 wall s (range) | M5 Max wall s (range) | M1 speed | M5 Max speed | Peak MiB M1 / M5 Max | WER M1 / M5 Max |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| TED 18:59 | Ultra FP16 | 13.46 (13.03–16.29) | 2.82 (2.20–3.26) | 84.7× | 406.2× | 2067 / 1984 | 9.76% / 9.79% |
| TED 18:59 | Ultra Q4 v2 | 14.85 (14.64–17.43) | 3.37 (3.02–3.73) | 76.7× | 337.6× | 428 / 594 | 9.14% / 9.18% |
| TED 18:59 | Whisper base.en | 8.48 (8.35–8.69) | 3.20 (2.74–3.45) | 134.3× | 356.8× | 584 / 724 | 10.24% / 10.24% |
| TED 18:59 | Whisper small.en | 26.92 (26.59–28.74) | 8.79 (8.57–10.44) | 42.3× | 129.6× | 1333 / 1466 | 8.15% / 8.08% |
| PT 29:47 | Ultra FP16 | 19.81 (19.58–20.42) | 3.93 (3.15–5.23) | 90.3× | 457.3× | 2091 / 2073 | — |
| PT 29:47 | Ultra Q4 v2 | 22.36 (22.32–22.38) | 5.16 (3.95–5.54) | 80.0× | 348.0× | 462 / 636 | — |
| PT 5:00 | Ultra FP16 | 4.18 (4.00–4.74) | 1.07 (0.91–1.16) | 71.9× | 280.4× | 2046 / 1924 | 4.15% / 4.05% |
| PT 5:00 | Ultra Q4 v2 | 4.69 (4.49–4.85) | 1.20 (1.09–1.44) | 64.0× | 250.5× | 389 / 537 | 3.74% / 3.85% |

Each metric is a separate median over six fresh CLI launches per model on TED and four per model on each Portuguese file. Speed is the median of audio duration divided by each wall time. Peak is the maximum simultaneous physical footprint of the CLI and its descendants sampled every 2–3 ms, then summarized across trials. It can miss short peaks and does not measure total GPU allocation.

On TED, Q4 v2 made 284 errors against 3,106 edited caption words on the M1, versus 303 for FP16, 318 for base.en and 253 for small.en. On the 988-word reviewed Portuguese excerpt, Q4 made 37 errors and FP16 made 41. The 1,787.58825 s lecture has no reviewed transcript. Its last speech segment ended at 1,783.67 s for both variants. The runner verified the last chunk reached the end of the recording. Text and segment hashes were stable across M1 repeats. Only base.en on TED matched the full text hash across chips.

## Method

The 16 GiB M1 ran macOS 26.2 on AC power with Low Power Mode off. The M5 Max ran macOS 27.0.1. The comparison selects 40 of the [102 reference trials](../ultra-v2.jsonl) by WAV SHA-256, variant and trial number. Both runs rotated model order. Only the M5 Max run interleaved earlier builds. System load varied. The M5 Max reference has no per-trial timestamps.

Follow the [build instructions](../README.md) and [Q4 packing instructions](../ultra.md#experimental-compact-ultra-weights) at the measured revision. Use Blood 0.0.26, Python 3.12, MLX 0.33.0 and the pinned Ultra snapshot. Warm each configuration on the JFK fixture before timing. Run from the Blood directory with the three verified WAVs and both local model directories.

```sh
suite=../experiments/transcription_benchmarks/datasets/unified-v2
export HF_HUB_OFFLINE=1 UV_OFFLINE=1 TRANSFORMERS_OFFLINE=1
unset FSCRIPT_PYTHON_BINARY PYTHONOPTIMIZE
python3 bench_ultra_memory.py "$LECTURE" "$ULTRA_DIR" --q4 "$Q4" --runs 4
python3 bench_ultra_memory.py "$TED" "$ULTRA_DIR" --q4 "$Q4" --manifest "$suite/en-ted-ken-robinson.json" --runs 6
python3 bench_ultra_memory.py "$PT" "$ULTRA_DIR" --q4 "$Q4" --manifest "$suite/pt-5min.json" --runs 4
```

All runs used eight Metal lanes with diarization disabled. The original wall timer includes the sampler, startup, cached model loading, media handling, inference, JSON output and teardown. Build, packing and scoring are outside it. An external wrapper recorded revision metadata and timestamps around each trial, including validation. Use `wall_s` for timing comparisons.

## Repeat with the new Q4 schedules on the same M1

Use [bench_paired.py](../bench_paired.py) for a fresh head-to-head comparison. This protocol is separate from the original 40 measurements above. The newer schedules have no M1 result in that series.

Build from a clean checkout with Blood 0.0.26 and run from `blood/`. Use Python 3.12, a primed uv cache for the [pinned worker](../README.md), the original M1 Q4 v2 weights, the original FP16 snapshot and the three local WAVs from the method above. Keep the Mac plugged in with Low Power Mode off. Record competing workloads.

```sh
set -eu
./build.sh
./build-metal.sh base.en
./build-metal.sh small.en
out=$(mktemp -d)
echo "$out"
uv run --no-project --offline --python 3.12 python bench_paired.py \
  --device 'Apple M1' --ted "$TED" --pt "$PT" --lecture "$LECTURE" \
  --fp16 "$ULTRA_DIR" --q4 "$Q4" > "$out/paired.jsonl"
test "$(wc -l < "$out/paired.jsonl")" -eq 68
```

The runner checks the actual chip, WAV and weight hashes, then warms each configuration on JFK. It uses a fresh CLI for each timed measurement with eight lanes and diarization off. Wall time includes sampling, process startup, model loading, audio handling, inference, output and teardown. Building, hashing, warmup and scoring are outside the timer. The peak is the maximum sampled simultaneous physical footprint of the process tree. Report the median of those peaks separately from allocator measurements.

* TED has six rounds of Ultra FP16, Q4, [compact](../ultra-compact.md), [bands](../ultra-bands.md), Whisper.blood base.en and small.en.
* Each Portuguese recording has four rounds of the four Ultra configurations. The reviewed five minutes and the full lecture are separate checks.
* Within each recording every configuration occupies each launch position once and immediately follows each other configuration once. Compare within rounds and report all rounds, including ranges and paired wins.
* Each model must reproduce its own same-chip control. Both schedules must match Q4 text, segment timestamps and decoder counts. A warning, missing footprint or changed output stops the run. Treat partial files as diagnostics. The full lecture has no WER reference.

Keep the 68 rows together. Use the [resident checks](../ultra-bands.md#reproduce) separately for encoder frames, decoder traces and allocator peaks. A local smoke test using the M5 Max controls is also supported with the exact device name and its own original Q4 weights. Keep that output out of the M1 comparison.
