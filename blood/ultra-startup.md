# Parallel Q4 v2 startup

The short Portuguese clip finished in 278.7 ms with parallel startup versus 319.5 ms serially. Parallel won 11 of the 12 paired wall times on this clip. Keep this switch experimental. Load time improved much more reliably than whole-file latency.

With `FSCRIPT_ULTRA_PARALLEL_LOAD=1`, the [Ultra worker](ultra_lanes.py) prepares the decoder arrays on the MLX CPU stream. One temporary thread starts the native Metal decoder and then loads the tokenizer while the main thread initializes the encoder. Both paths finish before the worker reports ready. The flag only applies to Q4 v2. It leaves the packed file at 392 MiB against 141 MiB for Whisper base.en and 465 MiB for small.en.

## Fresh-process trials

[76 individual runs](ultra-startup.jsonl) on an Apple M5 Max with cached local weights, eight lanes, the standard split encoder and diarization off. Each column reports a separate median except the range. Load is the time each engine reports internally. For Ultra it starts after Python imports and ends with a ready model. The implementations time different initialization work. Wall time is the direct comparison. It includes the process sampler, CLI, FFmpeg, runtime startup, inference, output and exit. First installation, packing, build and scoring are excluded. Each launch starts a new worker with filesystem and Python bytecode caches available. No resident inference timings are inferred here.

Peak and RSS sum simultaneous process-tree samples about every 2–3 ms. Shared pages may count multiple times and brief peaks can be missed. These are process measurements, separate from accelerator allocation and minimum model RAM. CPU is the user plus system time from wait4. Order reverses on even trials and rotates between pairs.

| Recording | Mode | Runs | Load ms | Wall s | Range s | Speed | CPU s | Peak MiB | RSS MiB | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| pt-15s | q4 | 12 | 115.4 | 0.319 | 0.253–0.417 | 47.0× | 0.072 | 345.1 | 200.6 | 2.70% |
| pt-15s | parallel | 12 | 82.5 | 0.279 | 0.214–0.326 | 53.8× | 0.071 | 325.6 | 202.4 | 2.70% |
| pt-5min | q4 | 6 | 127.2 | 1.016 | 0.783–1.152 | 295.7× | 0.240 | 537.2 | 282.7 | 3.85% |
| pt-5min | parallel | 6 | 82.2 | 1.015 | 0.752–1.961 | 295.7× | 0.233 | 520.0 | 264.6 | 3.85% |
| en-librispeech-50 | q4 | 4 | 126.1 | 0.759 | 0.741–0.820 | 305.8× | 0.208 | 523.9 | 285.2 | 1.27% |
| en-librispeech-50 | parallel | 4 | 88.6 | 0.771 | 0.662–1.144 | 301.6× | 0.207 | 512.1 | 265.3 | 1.27% |
| en-librispeech-50 | whisper-base.en | 4 | 81.1 | 1.025 | 0.962–1.446 | 226.5× | 0.282 | 563.2 | 357.5 | 3.30% |
| en-librispeech-50 | whisper-small.en | 4 | 145.6 | 3.746 | 3.182–3.931 | 62.0× | 0.399 | 1273.2 | 1007.7 | 1.77% |
| en-ted-ken-robinson | q4 | 4 | 135.8 | 3.073 | 2.965–5.360 | 370.7× | 0.845 | 582.5 | 314.4 | 9.18% |
| en-ted-ken-robinson | parallel | 4 | 88.7 | 3.197 | 2.961–3.347 | 356.4× | 0.753 | 581.4 | 295.9 | 9.18% |
| en-ted-ken-robinson | whisper-base.en | 4 | 86.6 | 3.619 | 3.581–3.646 | 314.7× | 0.907 | 706.1 | 452.7 | 10.24% |
| en-ted-ken-robinson | whisper-small.en | 4 | 160.5 | 11.273 | 10.593–12.062 | 101.1× | 1.152 | 1464.9 | 1109.9 | 8.08% |
| aula | q4 | 4 | 126.3 | 4.415 | 4.282–4.482 | 404.9× | 1.098 | 611.6 | 354.5 | — |
| aula | parallel | 4 | 82.1 | 4.423 | 4.275–4.550 | 404.1× | 1.157 | 613.0 | 341.4 | — |

The parallel worker loaded faster in all 30 pairs. End-to-end wins were 11/12 on the short clip, 3/6 on PT five minutes, 2/4 on LibriSpeech, 1/4 on TED and 2/4 on the lecture. TED wall time rose by 4.1% and LibriSpeech by 1.5%. The lecture used 1.4 MiB more peak physical footprint. Host load varied and the ranges overlap. In particular the Q4 serial TED run of 5.36 seconds is included. The small samples give no basis for a general speed claim.

[Integrity checks](test_ultra_results.py) match the text and timestamped segment hashes against the [previous series](ultra-wide.md) for every input and engine. Both Q4 schedules match decoder step and joint call counts too. The [hardware tests](test_startup.py) compare all nine native parameter buffers, encoder output, decoder decisions and words, and check cleanup when initialization fails. The edited TED captions favor small.en by 34 word edits in 3,106 words. See the [insertion, deletion and substitution breakdown](ultra-v2.md#what-accounts-for-the-ted-difference). The full Cozinha de Pedra lecture has no reviewed reference. No new claims about dictation, live capture, M1, energy or other workflows follow from offline file runs.

## Reproduction

Use the [build and audio instructions](ultra-wide.md#limits-and-reproduction) and the same build for both arms, with the Whisper helper and both models installed. From blood/ run the following with the local WAV paths set. The first command tests failure paths and requires the pinned MLX Python environment. CI validates the committed data separately.

```sh
export UV_OFFLINE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
suite=../experiments/transcription_benchmarks/datasets/unified-v2
FSCRIPT_TEST_Q4="$Q4" uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python -m unittest test_startup
python3 bench_wide.py "$SHORT" "$Q4" --parallel-load --runs 12 --manifest "$suite/pt-15s.json"
python3 bench_wide.py "$PT" "$Q4" --parallel-load --runs 6 --manifest "$suite/pt-5min.json"
python3 bench_wide.py "$LIBRI" "$Q4" --parallel-load --manifest "$suite/en-librispeech-50.json"
python3 bench_wide.py "$TED" "$Q4" --parallel-load --manifest "$suite/en-ted-ken-robinson.json"
python3 bench_wide.py "$LECTURE" "$Q4" --parallel-load
python3 -m unittest test_score test_ultra_results
```
