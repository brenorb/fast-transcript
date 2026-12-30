# Ultra Q4 v2 and overlapped audio reads

On an Apple M5 Max, Ultra Q4 v2 transcribed the 29:47 Cozinha de Pedra lecture in 5.16 seconds at 636 MiB peak physical footprint. Its words, punctuation and segment times matched the previous Q4 build on all five inputs. The FP16 path also matched its own baseline. The two precisions produce different transcripts.

On TED, Q4 v2 used 18% less physical memory than Whisper.blood base.en and made 33 fewer errors. Base.en finished 0.17 seconds earlier. Small.en made 34 fewer errors than Q4 v2 and took 2.60× as long. Q4 v2 still requires a larger weight file than base.en. These results leave both Ultra paths experimental for offline jobs. Regular CLI, SDK, meeting and dictation defaults are unchanged.

## Fresh CLI processes

[102 individual runs](ultra-v2.jsonl) on macOS 27.0.1 with eight lanes, diarization disabled, cached models and pinned local runtimes. Each recording rotates the launch order. Six rounds for TED, three for LibriSpeech, four elsewhere. Prior denotes [1718b86](https://github.com/brenorb/fast-transcript/commit/1718b86a948cfc1f0f363da89814e0b4234f3f1f) and the candidate uses the pipeline, kernel and converter through [3512c46](https://github.com/brenorb/fast-transcript/commit/3512c4693575cf3ed88a9fba849d294f1649887a). Every cell is a separate median. Wall time includes the wrapper, startup, media handling, model load, inference, JSON and teardown. Build, downloads, conversion and scoring are outside the timer. Host load varied substantially. Compare within this series and check the ranges before drawing conclusions about small timing differences.

| Recording | Model | Wall s | Range s | Speed | Load s | CPU s | Peak MiB | RSS MiB | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| TED 18:59 | FP16 prior | 2.794 | 2.62–3.38 | 407.9× | 0.166 | 0.935 | 2239 | 1389 | 9.79% |
| TED 18:59 | FP16 | 2.818 | 2.20–3.26 | 406.2× | 0.172 | 0.922 | 1984 | 1393 | 9.79% |
| TED 18:59 | Q4 v1 prior | 3.537 | 3.23–4.04 | 322.2× | 0.156 | 0.960 | 1286 | 665 | 9.18% |
| TED 18:59 | Q4 v2 | 3.374 | 3.02–3.73 | 337.6× | 0.178 | 0.882 | 594 | 324 | 9.18% |
| TED 18:59 | Whisper base.en | 3.202 | 2.74–3.45 | 356.8× | 0.123 | 1.191 | 724 | 471 | 10.24% |
| TED 18:59 | Whisper small.en | 8.787 | 8.57–10.44 | 129.6× | 0.214 | 1.518 | 1466 | 1111 | 8.08% |
| PT 29:47 | FP16 prior | 5.242 | 4.91–5.32 | 341.0× | 0.204 | 1.391 | 2256 | 1359 | — |
| PT 29:47 | FP16 | 3.929 | 3.15–5.23 | 457.3× | 0.203 | 1.292 | 2073 | 1394 | — |
| PT 29:47 | Q4 v1 prior | 5.424 | 4.25–5.85 | 329.6× | 0.148 | 1.416 | 1351 | 669 | — |
| PT 29:47 | Q4 v2 | 5.159 | 3.95–5.54 | 348.0× | 0.205 | 1.290 | 636 | 368 | — |
| LibriSpeech 3:52 | FP16 prior | 0.943 | 0.84–1.01 | 246.1× | 0.155 | 0.214 | 2111 | 1362 | 1.27% |
| LibriSpeech 3:52 | FP16 | 0.799 | 0.79–0.85 | 290.3× | 0.138 | 0.259 | 1934 | 1393 | 1.27% |
| LibriSpeech 3:52 | Q4 v1 prior | 0.871 | 0.84–0.99 | 266.4× | 0.098 | 0.213 | 1238 | 666 | 1.27% |
| LibriSpeech 3:52 | Q4 v2 | 0.864 | 0.83–1.29 | 268.5× | 0.171 | 0.229 | 537 | 288 | 1.27% |
| LibriSpeech 3:52 | Whisper base.en | 0.904 | 0.75–1.01 | 256.5× | 0.108 | 0.367 | 566 | 360 | 3.30% |
| LibriSpeech 3:52 | Whisper small.en | 3.462 | 3.03–3.85 | 67.0× | 0.192 | 0.491 | 1270 | 1004 | 1.77% |
| PT 5:00 | FP16 prior | 1.359 | 0.97–1.46 | 221.1× | 0.190 | 0.306 | 2106 | 1358 | 4.05% |
| PT 5:00 | FP16 | 1.071 | 0.91–1.16 | 280.4× | 0.194 | 0.283 | 1924 | 1395 | 4.05% |
| PT 5:00 | Q4 v1 prior | 1.186 | 1.11–1.36 | 253.8× | 0.132 | 0.311 | 1229 | 661 | 3.85% |
| PT 5:00 | Q4 v2 | 1.201 | 1.09–1.44 | 250.5× | 0.177 | 0.333 | 537 | 290 | 3.85% |
| PT 0:15 | FP16 prior | 0.519 | 0.46–0.63 | 29.0× | 0.130 | 0.079 | 1730 | 1356 | 2.70% |
| PT 0:15 | FP16 | 0.473 | 0.40–0.60 | 32.3× | 0.138 | 0.078 | 1733 | 1373 | 2.70% |
| PT 0:15 | Q4 v1 prior | 0.500 | 0.44–0.60 | 30.0× | 0.096 | 0.081 | 780 | 579 | 2.70% |
| PT 0:15 | Q4 v2 | 0.442 | 0.39–0.51 | 33.9× | 0.123 | 0.076 | 351 | 206 | 2.70% |

[Peak](bench_footprint.c) sums simultaneous physical footprints of the CLI and its descendants, sampled about every 2–3 ms. RSS is the maximum sum of their reported resident sizes. Short peaks may be missed. Shared pages may be counted repeatedly in RSS. Clean file-backed data can be evicted and is accounted differently from private allocations. Neither number is the full GPU allocation or a minimum RAM requirement. CPU is wait4 user plus system seconds for the job. The compressed weight file is 392 MiB, versus 404 MiB for v1, 1,198 MiB for FP16, 141 MiB for base.en and 465 MiB for small.en. Creating a local packed copy preserves the original file and adds disk use.

## What accounts for the TED difference?

[Word edit counts](ultra-v2-edits.jsonl) against 3,106 words in edited captions. The [scorer](score.py) lowercases, removes punctuation and counts minimum word edits. Multiple optimal alignments can exist. It prefers diagonal matches or substitutions, then deletions, then insertions. The breakdown can vary with tie handling even when WER stays constant.

| Model | Hypothesis words | Insertions | Substitutions | Deletions | Total | WER |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Ultra Q4 v2 | 3,305 | 213 | 58 | 14 | 285 | 9.18% |
| Whisper base.en | 3,207 | 148 | 123 | 47 | 318 | 10.24% |
| Whisper small.en | 3,224 | 145 | 79 | 27 | 251 | 8.08% |

Q4 v2 adds 68 more words relative to the captions than small.en, while making 21 fewer substitutions and 13 fewer deletions. A caption can omit genuine speech. This alignment cannot establish how many extra words were actually spoken. A [listening review of 50 isolated differences](ultra-ted-review.md) found audible restarts and hesitations. The original scores stand. There is no filter removing repetitions or filler words to improve a score. LibriSpeech uses the 50 human transcripts in manifest order with the 50 clips concatenated without gaps. The Portuguese five-minute reference comes from a human-reviewed Ultra draft. The complete [YouTube lecture](https://www.youtube.com/watch?v=QSdh8Gj0mEg) has no reviewed full reference. Matching output hashes test preservation, not independent accuracy. The English-only models were evaluated on English.


## Warm inference and allocation checks

[Resident inference](ultra-v2-warm.jsonl) covers the first eight verified pieces after one warmup, excluding loading, audio I/O and word formatting. The worker types stay loaded together and the benchmark restores each allocator setting when switching. Each row uses 12 trials. Both versions matched the original token and duration trace for their respective precision. The English-only helpers exit after each recording, so they have no equivalent in this warm sequence.

| Case | Model | Audio s | Encoder ms | Decoder ms | Total ms |
| --- | --- | ---: | ---: | ---: | ---: |
| en-ted-ken-robinson | FP16 prior | 220.86 | 487.5 | 48.6 | 530.9 |
| en-ted-ken-robinson | FP16 | 220.86 | 498.2 | 44.7 | 532.8 |
| en-ted-ken-robinson | Q4 v1 prior | 220.86 | 554.4 | 42.1 | 589.2 |
| en-ted-ken-robinson | Q4 v2 | 220.86 | 622.2 | 39.5 | 662.5 |
| pt-5min | FP16 prior | 213.85 | 458.5 | 38.3 | 492.9 |
| pt-5min | FP16 | 213.85 | 420.3 | 35.3 | 457.8 |
| pt-5min | Q4 v1 prior | 213.85 | 565.4 | 36.9 | 604.7 |
| pt-5min | Q4 v2 | 213.85 | 576.4 | 37.1 | 611.1 |

[Allocation probes](ultra-v2-allocations.jsonl) are separate launches of an instrumented worker sampling Metal currentAllocatedSize about every millisecond with extra checkpoints at model load, encode and decode. MLX reports active peak and idle cache independently. Each probe matched the normal transcript hash. These counters overlap the process measurements. The [earlier independent Metal probe](ultra-memory.md#allocation-cross-check) for Whisper.blood measured 618 MiB for base.en and 1,690 MiB for small.en on the same TED audio.

| Recording | Model | Metal peak MiB | MLX active peak MiB | End cache MiB |
| --- | --- | ---: | ---: | ---: |
| TED 18:59 | Q4 v2 | 599 | 543 | 32 |
| TED 18:59 | FP16 | 1923 | 1774 | 129 |
| PT 29:47 | Q4 v2 | 607 | 584 | 33 |
| PT 29:47 | FP16 | 1916 | 1774 | 119 |
| LibriSpeech 3:52 | Q4 v2 | 581 | 540 | 26 |
| LibriSpeech 3:52 | FP16 | 1909 | 1757 | 128 |

The resident Q4 median rose from 589 to 663 ms for the TED batch and from 605 to 611 ms for the Portuguese batch. On the five-minute file Q4 v2 also took 15 ms longer end to end. These are tradeoffs for lower memory. Existing Q4 directories continue to work. The main transcription defaults have not changed.

## Reproduce on Apple silicon

Follow the [local setup](README.md) and [packing instructions](ultra.md#experimental-compact-ultra-weights). Keep a separate prior build from 1718b86 in OLD and generate Q4_V1 with that checkout's converter. Use the verified WAV files described in the [first comparison](ultra.md#reproduce-on-apple-silicon). Run from the new Blood directory.

```sh
suite=../experiments/transcription_benchmarks/datasets/unified-v2
export HF_HUB_OFFLINE=1 UV_OFFLINE=1 TRANSFORMERS_OFFLINE=1
python3 bench_ultra_memory.py "$TED" "$ULTRA_DIR" --baseline "$OLD/fscript" --baseline-q4 "$Q4_V1" --q4 build/ultra-q4-v2 --manifest "$suite/en-ted-ken-robinson.json" --runs 6
python3 bench_ultra_memory.py "$LECTURE" "$ULTRA_DIR" --baseline "$OLD/fscript" --baseline-q4 "$Q4_V1" --q4 build/ultra-q4-v2 --runs 4
./build/fscript "$TED" --model ultra --model-dir build/ultra-q4-v2 --lanes 8 -D --json --stdout | python3 score.py "$suite/en-ted-ken-robinson.json"
uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python bench_ultra_warm.py "$TED" "$ULTRA_DIR" "$suite/en-ted-ken-robinson.json" --baseline "$OLD" --baseline-q4 "$Q4_V1" --q4 build/ultra-q4-v2
```

See the [matched M1 and M5 Max trials](ultra-m1/README.md) for the same TED and Portuguese recordings. These batch file measurements leave energy, GPU utilization and end-to-end live, speaker, desktop and URL behavior unverified.
