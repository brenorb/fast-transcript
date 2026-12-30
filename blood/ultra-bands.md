# Four bands of relative position scores

Keep the standard schedule. On M5 Max the four-band mode finished the lecture 6.4% faster than stock at a 12.5 MiB higher median peak. Against compact, it saved 9.25 MiB on the lecture with nearly identical time. On TED it took 36 ms longer than compact and used another 7.1 MiB. The shorter Portuguese recording of 15 seconds took the stock fallback in every mode. No M1 result is available for this change.

All 54 Portuguese runs preserved text and segment times. An additional [frame comparison](ultra-bands-frames.jsonl) reran the five files with the CLI cuts, then compared stock and bands on each batch. All 43,479 valid frames, lane lengths and decoder traces matched across 20 batches, including 15 eligible batches and five fallbacks.

This experiment keeps every attention key. The stock encoder scores all `2t-1` offsets for each query, then selects `t` consecutive offsets. For queries starting at row `i` the first offset is `t-1-i`. A group of `u` queries therefore needs only `t+u-1` offsets in total. The [opt-in worker](ultra_lanes.py) splits queries into four groups of width `ceil(t/4)`, reverses the order of the relative windows, and uses MLX to project them together. The Metal kernel selects the correct offset for each original key and masks invalid keys. Padding the queries at the end and relative positions at the beginning keeps the original offsets even when the last group is short.

At 376 frames the last dimension of the score tensor shrinks from 751 to 469. This does not predict the peak footprint. The input windows can require extra copies, the allocation cache can retain buffers and the peak can occur elsewhere. The [compact path](ultra-compact.md) still handles the other projections. It has the same eight-lane entry conditions and the same fallback to the standard schedule. No change to model weights, time resolution, chunking, decoder, cleanup or defaults.

An earlier local prototype accumulated the matrix product directly in a Metal SIMD group. It changed 6,659 mask values in the first TED layer and two decoder traces on the reviewed Portuguese excerpt on M5 Max. That implementation was discarded.

## M5 Max results

[90 fresh CLI runs](ultra-bands.jsonl) on 2026-12-30 at [88adebd](https://github.com/brenorb/fast-transcript/commit/88adebdf1555e825a91199147fadfbdb72e43735), using the [same five inputs, weights and sampling](ultra-compact.md#fresh-cli-launches) with the new worker in all arms. Six rounds per file, eight lanes, offline, no diarization. All text and segment hashes, last segment times, step counts and joint calls matched stock. Each column is a median except the range and paired wins over stock. Wall time includes loading the cached model, audio handling, inference, output and teardown. Peak is the highest sampled simultaneous physical footprint of the process tree per run, in MiB. CPU sums user and system seconds. The sampler may miss short peaks. System load varied.

| Recording | Mode | Wall s | Range s | Wins | Speed | Load s | Encoder s | Decoder s | CPU s | Peak MiB | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| TED | q4 | 2.329 | 2.243–2.485 | — | 489.1× | 0.095 | 1.811 | 0.180 | 0.544 | 572.2 | 9.18% |
| TED | compact | 2.154 | 1.909–2.256 | 6/6 | 529.0× | 0.100 | 1.674 | 0.171 | 0.560 | 590.3 | 9.18% |
| TED | bands | 2.190 | 2.112–2.268 | 6/6 | 520.2× | 0.096 | 1.690 | 0.180 | 0.546 | 597.5 | 9.18% |
| Lecture | q4 | 3.675 | 3.620–3.786 | — | 486.4× | 0.097 | 3.022 | 0.296 | 0.854 | 616.6 | — |
| Lecture | compact | 3.437 | 3.272–3.516 | 6/6 | 520.1× | 0.101 | 2.780 | 0.293 | 0.841 | 638.3 | — |
| Lecture | bands | 3.439 | 3.314–3.542 | 6/6 | 519.9× | 0.099 | 2.777 | 0.301 | 0.836 | 629.1 | — |
| PT 5 min | q4 | 0.769 | 0.744–0.825 | — | 390.3× | 0.105 | 0.456 | 0.050 | 0.212 | 523.8 | 3.85% |
| PT 5 min | compact | 0.757 | 0.637–0.825 | 5/6 | 396.4× | 0.107 | 0.437 | 0.051 | 0.216 | 551.3 | 3.85% |
| PT 5 min | bands | 0.744 | 0.720–0.792 | 6/6 | 403.3× | 0.106 | 0.424 | 0.051 | 0.221 | 542.9 | 3.85% |
| LibriSpeech | q4 | 0.617 | 0.589–0.719 | — | 375.8× | 0.104 | 0.333 | 0.026 | 0.176 | 524.8 | 1.27% |
| LibriSpeech | compact | 0.592 | 0.554–0.612 | 5/6 | 391.8× | 0.106 | 0.305 | 0.025 | 0.174 | 557.5 | 1.27% |
| LibriSpeech | bands | 0.588 | 0.562–0.619 | 5/6 | 394.3× | 0.107 | 0.308 | 0.025 | 0.174 | 556.8 | 1.27% |
| PT 15 s | q4 | 0.230 | 0.221–0.347 | — | 65.2× | 0.084 | 0.039 | 0.007 | 0.049 | 346.7 | 2.70% |
| PT 15 s | compact | 0.240 | 0.231–0.290 | 1/6 | 62.4× | 0.093 | 0.040 | 0.007 | 0.051 | 348.2 | 2.70% |
| PT 15 s | bands | 0.236 | 0.220–0.265 | 2/6 | 63.4× | 0.086 | 0.040 | 0.007 | 0.050 | 346.2 | 2.70% |

The Portuguese excerpt has a human-reviewed draft. The full lecture lacks a reviewed transcript. Matching hashes protect the existing output without establishing independent accuracy. The TED word error rate uses edited captions. See the [separate listening review](ultra-ted-review.md).

## Warm inference and allocation

[32 resident measurements](ultra-bands-warm.jsonl) alternate schedules on the same loaded model after one warmup each. Only the first eight verified pieces are included. The timer excludes model loading, file I/O and word assembly. All valid features and token and duration traces matched. Each row has eight trials.

| Recording | Mode | Audio s | Encoder ms | Decoder ms | Total ms | Peak MLX MiB |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| TED | q4 | 220.86 | 430.9 | 35.8 | 467.7 | 545.5 |
| TED | bands | 220.86 | 381.1 | 32.8 | 414.2 | 568.0 |
| PT 5 min | q4 | 213.85 | 389.7 | 33.9 | 423.6 | 537.6 |
| PT 5 min | bands | 213.85 | 329.9 | 32.1 | 361.5 | 566.5 |

[Separate fresh processes](ultra-bands-allocations.jsonl) also recorded the MLX allocator high-water mark and sampled Metal allocation per worker. One probe per cell. These counters overlap and neither is the process footprint or minimum required RAM.

| Recording | Mode | MLX MiB | Metal MiB |
| --- | --- | ---: | ---: |
| TED | q4 | 568.8 | 604.2 |
| TED | compact | 581.1 | 630.3 |
| TED | bands | 575.7 | 622.1 |
| PT 5 min | q4 | 537.6 | 585.1 |
| PT 5 min | compact | 571.2 | 627.5 |
| PT 5 min | bands | 566.5 | 612.3 |
| Lecture | q4 | 552.4 | 592.9 |
| Lecture | compact | 582.8 | 629.2 |
| Lecture | bands | 572.6 | 618.7 |

## Reproduce

Use the [Q4 v2 setup](ultra-compact.md#reproduce) with the model packed on the device being measured. Record the chip and the local weight hash. Run in the Blood directory with a warm download cache. In a normal CLI invocation, only `FSCRIPT_ULTRA_WIDE=bands` opts into this path. The benchmark runner sets the variable for each trial.

```sh
set -eu
./build.sh
export FSCRIPT_TEST_Q4="$Q4" UV_OFFLINE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
unset FSCRIPT_ULTRA_PARALLEL_LOAD FSCRIPT_ULTRA_WIDE FSCRIPT_PYTHON_BINARY
suite=../experiments/transcription_benchmarks/datasets/unified-v2
run_mlx() {
  uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python "$@"
}
run_mlx -m unittest test_wide
python3 bench_wide.py "$TED" "$Q4" --bands --runs 6 --manifest "$suite/en-ted-ken-robinson.json"
python3 bench_wide.py "$LECTURE" "$Q4" --bands --runs 6
python3 bench_wide.py "$PT" "$Q4" --bands --runs 6 --manifest "$suite/pt-5min.json"
python3 bench_wide.py "$LIBRI" "$Q4" --bands --runs 6 --manifest "$suite/en-librispeech-50.json"
python3 bench_wide.py "$SHORT" "$Q4" --bands --runs 6 --manifest "$suite/pt-15s.json"
run_mlx bench_wide.py "$PT" "$Q4" --bands --resident --runs 8 --manifest "$suite/pt-5min.json"
run_mlx bench_wide.py "$TED" "$Q4" --bands --resident --runs 8 --manifest "$suite/en-ted-ken-robinson.json"
```

The [tests](test_wide.py) compare the projected masks against full matrix products for all four length remainders and check real-model features, lane lengths and decoder traces. The [runner](bench_wide.py) compares fresh processes for stock, compact and bands in all six orders. Resident checks compare stock and bands directly. A device that changes valid features or transcript output should keep the control. Use the original [M1 controls](ultra-m1/README.md) on that chip and keep its results separate.
