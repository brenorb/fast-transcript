# Ultra Q4 v2 with eight encoder lanes

Keep this mode opt-in. On the Apple M5 Max, the 29:47.588 Cozinha de Pedra recording took 4.435 s with the [wide encoder](https://github.com/brenorb/fast-transcript/commit/d062390bec9ad721bbccf285bb416ec9e1b0a491), down from 4.576 s with the [original schedule](https://github.com/brenorb/fast-transcript/commit/1a7dfef8fb96a6a536a4e82e8cb0cea795602425). Median peak footprint rose from 622.5 to 631.3 MiB. The wide path lost to the original on TED and LibriSpeech in fresh processes. Both Ultra modes beat Whisper.blood base.en on median wall time, footprint and WER on both English recordings in this series. The TED order differed in the [earlier runs](ultra-v2.md). There is no consistent overall win. Whisper small.en still made 34 fewer TED word errors than Ultra.

## Fresh processes

[56 runs](ultra-wide.jsonl) on macOS 27.0.1. The CLI used eight lanes, cached local models, no diarization and the same WAV for each recording. Each input has four rounds, reversing the order on even rounds and rotating it between pairs. Each cell is a separate median except the wall range. Wall seconds include CLI start, media processing, worker and model startup, inference, output and shutdown. Downloads, packing, build and scoring are outside the timer. CPU seconds include user and system time. Peak physical footprint and RSS sum the CLI tree at each sample, typically every 2–3 ms. Shared pages can be counted more than once. The Whisper helper does not expose a separate encoder time.

| Recording | Mode | Runs | Wall s | Range s | Speed | Load s | Encoder s | CPU s | Peak MiB | RSS MiB | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| ted | q4 | 4 | 3.062 | 1.94–3.40 | 372.5× | 0.131 | 2.335 | 0.786 | 602.7 | 319.2 | 9.18% |
| ted | wide | 4 | 3.387 | 3.26–4.18 | 336.7× | 0.115 | 2.640 | 0.672 | 591.9 | 314.8 | 9.18% |
| ted | whisper-base.en | 4 | 3.587 | 3.43–3.82 | 318.0× | 0.081 | — | 0.831 | 714.4 | 461.0 | 10.24% |
| ted | whisper-small.en | 4 | 11.891 | 10.80–12.12 | 95.8× | 0.131 | — | 0.938 | 1463.6 | 1108.8 | 8.08% |
| aula | q4 | 4 | 4.576 | 4.51–4.92 | 390.6× | 0.122 | 3.642 | 1.032 | 622.5 | 359.1 | — |
| aula | wide | 4 | 4.435 | 4.39–4.57 | 403.1× | 0.124 | 3.523 | 1.044 | 631.3 | 357.2 | — |
| pt | q4 | 4 | 1.030 | 0.99–1.11 | 291.3× | 0.133 | 0.523 | 0.267 | 525.4 | 287.4 | 3.85% |
| pt | wide | 4 | 0.991 | 0.85–1.26 | 304.6× | 0.142 | 0.487 | 0.271 | 538.1 | 287.6 | 3.85% |
| libri | q4 | 4 | 0.743 | 0.74–0.94 | 312.3× | 0.121 | 0.329 | 0.200 | 535.0 | 286.9 | 1.27% |
| libri | wide | 4 | 0.781 | 0.73–0.85 | 297.6× | 0.122 | 0.331 | 0.193 | 547.8 | 291.9 | 1.27% |
| libri | whisper-base.en | 4 | 0.828 | 0.71–0.88 | 280.8× | 0.089 | — | 0.289 | 561.5 | 355.6 | 3.30% |
| libri | whisper-small.en | 4 | 3.299 | 2.57–3.47 | 70.3× | 0.165 | — | 0.458 | 1271.2 | 1005.6 | 1.77% |
| short | q4 | 4 | 0.429 | 0.40–0.57 | 35.1× | 0.115 | 0.048 | 0.071 | 350.4 | 205.9 | 2.70% |
| short | wide | 4 | 0.399 | 0.38–0.44 | 37.7× | 0.116 | 0.040 | 0.071 | 352.8 | 207.5 | 2.70% |

TED is the 18:59 Ken Robinson talk with edited captions. LibriSpeech contains 50 clips (3:52) in manifest order. PT and short use the five-minute and 15-second Portuguese fixtures. Aula is the recovered [YouTube lecture](https://www.youtube.com/watch?v=QSdh8Gj0mEg), which lacks a complete human reference. The English-only Whisper models ran on English. The packed Q4 weights still occupy 392 MiB on disk, versus 141 MiB for base.en and 465 MiB for small.en.

The wide mode won 3 of 4 pairs on the lecture, 2 of 4 on PT, 1 of 4 on TED and 2 of 4 on LibriSpeech. Host load varied. The 15-second control never enters the wide path, so its timing difference illustrates noise. The sample is too small to assign a precise gain. On all five recordings both schedules matched the prior Q4 text, timestamped segments, decoder step counts and joint call counts.

## Resident inference

[48 measurements](ultra-wide-warm.jsonl) alternate the two schedules on one loaded model after a warmup of each. Each trial runs the first eight verified lanes, including feature extraction and decoding. Model load, WAV reads and word formatting are excluded. Both schedules gave byte-identical encoder tensors and identical token and duration traces. Wide won 10 of 12 pairs on TED and 11 of 12 on PT. These are worker measurements. The CLI starts a fresh worker for each file.

| Recording | Mode | Runs | Total ms | Encoder ms | Decoder ms | MLX peak MiB | MLX cache MiB |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| res-ted | q4 | 12 | 578.6 | 531.1 | 46.1 | 545.5 | 35.3 |
| res-ted | wide | 12 | 536.1 | 490.7 | 43.5 | 557.7 | 35.2 |
| res-pt | q4 | 12 | 509.1 | 471.7 | 38.8 | 537.6 | 33.7 |
| res-pt | wide | 12 | 492.5 | 452.8 | 38.8 | 548.0 | 37.0 |

[Independent allocation probes](ultra-wide-allocations.jsonl) sampled Metal currentAllocatedSize about every millisecond plus model load, encode and decode checkpoints, in separate processes. The worker also reported MLX's active peak and final cache. The columns overlap and cannot be added to process footprint or interpreted as minimum RAM.

| Recording | Mode | Metal peak MiB | MLX peak MiB | Final cache MiB |
| --- | --- | ---: | ---: | ---: |
| TED | q4 | 592.2 | 543.1 | 32.4 |
| TED | wide | 599.0 | 557.7 | 33.9 |
| Aula | q4 | 590.1 | 543.1 | 33.3 |
| Aula | wide | 599.0 | 557.7 | 34.6 |
| PT | q4 | 586.5 | 536.6 | 33.0 |
| PT | wide | 589.0 | 548.0 | 33.0 |

## Limits and reproduction

The front end works on at most four lanes at a time. The wide path joins the reduced features, combines the relative attention shift, scale and key mask in a single Metal kernel, and submits one sublayer at a time. Small synthetic batches exposed FP16 differences when regrouped, including five-row batches with just one row in the second group. The final guard restricts the new path to eight lanes with a longest lane of at least 25 s. It was added after timing. All timed inputs already followed that rule. Full groups had a longest lane over 27 s. Final groups had one, two or four rows. A repeat with the guard on all five recordings verified text, segment times, duration, decoder steps and joint calls with each mode. [GPU tests](test_wide.py) check masking against independent indexing, exact output tensors, decoder decisions and fallback dispatch.

Follow the [build instructions](README.md) on Apple silicon. Set Q4 to the packed v2 model directory and OLD to the previous build directory containing the Whisper helper and both English weight files. Use the [same local audio](ultra.md#reproduce-on-apple-silicon) and the pinned Python environment from the worker for MLX. Run from blood/. The other manifests are en-librispeech-50, pt-5min and pt-15s. Omit the manifest for the lecture. Hardware CI does not rerun these timings. The recorded-result checks use only Python's standard library.

```sh
suite=../experiments/transcription_benchmarks/datasets/unified-v2
export UV_OFFLINE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
python3 bench_wide.py "$TED" "$Q4" --baseline "$OLD/fscript" --manifest "$suite/en-ted-ken-robinson.json"
python3 bench_wide.py "$LECTURE" "$Q4" --baseline "$OLD/fscript"
uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python bench_wide.py "$TED" "$Q4" --manifest "$suite/en-ted-ken-robinson.json" --resident --runs 12
FSCRIPT_TEST_Q4="$Q4" uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python -m unittest test_wide
python3 -m unittest test_score test_ultra_results
```

No new measurements of energy, GPU utilization, M1, URL downloads, speakers, meetings, dictation or desktop interaction are included.
