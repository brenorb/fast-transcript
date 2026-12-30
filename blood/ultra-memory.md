# Memory and recognition on Apple M5 Max

The [original worker](https://github.com/brenorb/fast-transcript/commit/8380b7831f4318bd5b1084f6a17bb7000c0efe74) retained multiple gigabytes of unused MLX buffers. The [bounded encoder](ultra.md#bounded-encoder-storage) preserves the original transcript and segment hashes on every recording below. The compact Q4 variant changes decisions and stays opt-in.

On TED, FP16 cuts the tree peak by 78% and runs faster than base.en. Q4 cuts it by 87% and fits under small.en. Base.en still uses less memory and is faster on the shorter LibriSpeech input. Small.en makes the fewest TED errors. The longer Portuguese file lacks a reviewed reference. Neither new variant wins on every metric. Keep the regular CLI, standard Ultra SDK, live and dictation defaults unchanged.

## Fresh processes

[All 67 runs](ultra-memory.jsonl) used the same Blood CLI and cached local models on macOS 27.0.1 with eight lanes and diarization disabled. Each row shows separate medians of five launches on TED or three elsewhere. Order rotates after each round. Wall seconds include the wrapper, CLI and worker startup, FFmpeg, model loading, inference, JSON and teardown. Load is the worker's model setup time. CPU is the sum of user and system seconds returned by wait4 for the CLI job. It excludes GPU execution time. Builds, downloads, packing and scoring are outside the timer. Host load varied and these ranges overlap. Small differences in speed are inconclusive.

| Audio | Model | Wall s | Range s | Speed | Load s | CPU s | Tree MiB | Process MiB | Errors | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| TED · EN 18:59 | Ultra 8380b78 | 2.742 | 2.33–3.06 | 415.5× | 0.167 | 0.817 | 10375 | 10314 | 304 | 9.79% |
| TED · EN 18:59 | Ultra FP16 | 2.854 | 2.34–3.48 | 399.2× | 0.145 | 0.766 | 2233 | 2171 | 304 | 9.79% |
| TED · EN 18:59 | Ultra Q4 | 3.385 | 2.99–3.55 | 336.5× | 0.112 | 0.944 | 1316 | 1269 | 285 | 9.18% |
| TED · EN 18:59 | Whisper base.en | 3.124 | 3.07–3.40 | 364.7× | 0.120 | 1.204 | 709 | 590 | 318 | 10.24% |
| TED · EN 18:59 | Whisper small.en | 9.169 | 8.78–10.13 | 124.2× | 0.210 | 1.430 | 1474 | 1339 | 251 | 8.08% |
| Cozinha de Pedra · PT 29:47 | Ultra 8380b78 | 3.999 | 3.89–4.02 | 447.0× | 0.160 | 1.389 | 15272 | 15216 | — | — |
| Cozinha de Pedra · PT 29:47 | Ultra FP16 | 4.366 | 4.11–4.58 | 409.4× | 0.164 | 1.338 | 2258 | 2200 | — | — |
| Cozinha de Pedra · PT 29:47 | Ultra Q4 | 4.418 | 4.36–4.48 | 404.6× | 0.150 | 1.391 | 1311 | 1251 | — | — |
| PT 5:00 | Ultra 8380b78 | 0.947 | 0.80–1.13 | 316.8× | 0.095 | 0.171 | 4457 | 4417 | 40 | 4.05% |
| PT 5:00 | Ultra FP16 | 0.997 | 0.78–1.19 | 300.9× | 0.111 | 0.198 | 2101 | 2078 | 40 | 4.05% |
| PT 5:00 | Ultra Q4 | 1.065 | 0.97–2.58 | 281.8× | 0.077 | 0.196 | 1210 | 1177 | 38 | 3.85% |
| LibriSpeech · EN 3:52 | Ultra 8380b78 | 0.981 | 0.70–0.99 | 236.5× | 0.188 | 0.232 | 3403 | 3359 | 10 | 1.27% |
| LibriSpeech · EN 3:52 | Ultra FP16 | 0.966 | 0.75–1.14 | 240.1× | 0.154 | 0.247 | 2112 | 2083 | 10 | 1.27% |
| LibriSpeech · EN 3:52 | Ultra Q4 | 0.853 | 0.85–0.94 | 271.9× | 0.098 | 0.214 | 1235 | 1209 | 10 | 1.27% |
| LibriSpeech · EN 3:52 | Whisper base.en | 0.696 | 0.68–0.71 | 333.2× | 0.089 | 0.294 | 561 | 538 | 26 | 3.30% |
| LibriSpeech · EN 3:52 | Whisper small.en | 3.469 | 2.66–3.77 | 66.9× | 0.145 | 0.436 | 1270 | 1247 | 14 | 1.77% |
| PT 0:15 | Ultra 8380b78 | 0.451 | 0.43–0.61 | 33.2× | 0.116 | 0.071 | 1970 | 1952 | 1 | 2.70% |
| PT 0:15 | Ultra FP16 | 0.501 | 0.42–0.52 | 29.9× | 0.130 | 0.078 | 1702 | 1692 | 1 | 2.70% |
| PT 0:15 | Ultra Q4 | 0.424 | 0.41–0.49 | 35.4× | 0.085 | 0.070 | 788 | 769 | 1 | 2.70% |

The [sampler](bench_footprint.c) sums simultaneous physical footprints for the CLI and its descendants about every 2–3 ms, then takes the maximum. Process is the largest single process lifetime peak observed via proc_pid_rusage. Sampling can miss short peaks. These are different views of runtime memory. Never add them or add Metal allocations to either. They depend on the workload and machine. Weight files on disk occupy 1,198 MiB for Ultra, 404 MiB for Q4, 141 MiB for base.en and 465 MiB for small.en. A local conversion retains the FP16 source.

Each manifest is verified against the WAV, including the 50 LibriSpeech utterances concatenated in manifest order without gaps. All engines consume that contiguous audio. LibriSpeech and TED use different references, human dataset text and edited captions respectively. The Portuguese five-minute reference is a human-reviewed Ultra draft. [Scoring](bench_lanes.py) removes punctuation and lowercases before word edit distance. Matching full-text and segment hashes checks punctuation and timings against the prior build. WER does not independently validate either. The full lecture uses the [recovered YouTube recording](https://www.youtube.com/watch?v=QSdh8Gj0mEg). The English-only Whisper models were evaluated on English. This series covers local files. It does not establish energy use, GPU utilization, dictation, URL or live meeting performance.

## Allocation cross-check

[Independent probes](ultra-allocations.jsonl) in separate processes sampled Metal currentAllocatedSize about every millisecond and at worker checkpoints. For Ultra they also read MLX peak active bytes and end-of-run cached bytes. Each probe transcript matched its corresponding CLI output. Metal and MLX describe overlapping allocations. These probes include a sampler and exclude the parent process. Their times are excluded from CLI results.

| Input | Model | Metal peak MiB | MLX peak active MiB | MLX cache at end MiB |
| --- | --- | ---: | ---: | ---: |
| TED · EN 18:59 | Ultra 8380b78 | 10028 | 2330 | 8826 |
| TED · EN 18:59 | Ultra FP16 | 1986 | 1832 | 129 |
| TED · EN 18:59 | Ultra Q4 | 965 | 887 | 48 |
| TED · EN 18:59 | Whisper base.en | 618 | — | — |
| TED · EN 18:59 | Whisper small.en | 1690 | — | — |
| Cozinha de Pedra · PT 29:47 | Ultra 8380b78 | 14878 | 2309 | 13676 |
| Cozinha de Pedra · PT 29:47 | Ultra FP16 | 1961 | 1798 | 129 |
| Cozinha de Pedra · PT 29:47 | Ultra Q4 | 962 | 887 | 50 |
| PT 5:00 | Ultra FP16 | 1903 | 1742 | 126 |
| PT 5:00 | Ultra Q4 | 943 | 864 | 49 |

The baseline TED worker ended with 8.62 GiB in the cache. Its active MLX peak was 2.28 GiB. The difference explains why the process peak alone would greatly overstate the size of the loaded model.

## Resident models

[Warm runs](ultra-memory-warm.jsonl) time feature extraction through decoded token and duration decisions for the first eight verified parts. Three workers remain loaded in one process with their respective cache settings restored before each turn. One warmup per model precedes nine measurements in rotating order. Timers exclude audio I/O, conversion to words and output. The FP16 traces matched every original token and duration. The Whisper helper exits after each file, so no equivalent warm measurement was made for it.

| Input | Model | Audio s | Encoder ms | Decoder ms | Total ms |
| --- | --- | ---: | ---: | ---: | ---: |
| en-ted-ken-robinson | Ultra 8380b78 | 220.86 | 390.3 | 44.6 | 437.8 |
| en-ted-ken-robinson | Ultra FP16 | 220.86 | 408.8 | 43.0 | 451.9 |
| en-ted-ken-robinson | Ultra Q4 | 220.86 | 466.9 | 49.6 | 516.5 |
| pt-5min | Ultra 8380b78 | 213.85 | 374.3 | 48.8 | 423.6 |
| pt-5min | Ultra FP16 | 213.85 | 364.0 | 42.5 | 406.1 |
| pt-5min | Ultra Q4 | 213.85 | 417.2 | 42.5 | 458.6 |

## Reproduce

For this historical series use the build and Q4 converter from 1718b86 in the Blood directory. See [Q4 v2](ultra-v2.md) for the newer converter. Set OLD to the separate build directory from 8380b78, including its worker, driver and shader. Cache the pinned packages and local models before timing. Use the same TED, Portuguese and lecture WAVs as in the [original comparison](ultra.md#reproduce-on-apple-silicon).

```sh
suite=../experiments/transcription_benchmarks/datasets/unified-v2
pt=../experiments/transcription_benchmarks/audio/audio_5min_16k_mono.wav
export HF_HUB_OFFLINE=1 UV_OFFLINE=1 TRANSFORMERS_OFFLINE=1
python3 bench_ultra_memory.py "$TED" "$ULTRA_DIR" --baseline "$OLD/fscript" --q4 build/ultra-q4 --manifest "$suite/en-ted-ken-robinson.json" --runs 5
python3 bench_ultra_memory.py "$LECTURE" "$ULTRA_DIR" --baseline "$OLD/fscript" --q4 build/ultra-q4
python3 bench_ultra_memory.py "$pt" "$ULTRA_DIR" --baseline "$OLD/fscript" --q4 build/ultra-q4 --manifest "$suite/pt-5min.json"
uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python bench_ultra_warm.py "$TED" "$ULTRA_DIR" "$suite/en-ted-ken-robinson.json" --baseline "$OLD" --q4 build/ultra-q4
```
