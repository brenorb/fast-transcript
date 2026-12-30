# Pause partition + batched Parakeet decoder — 2026-12-29

Inspiration: https://x.com/heman10x/status/2137983572955070759 (Whisper/Metal, 8 lanes; distinct architecture). This experiment uses Fast Transcript's cached Parakeet-TDT v3 INT8 ONNX and follows the greedy blank/state update, 250-ms leading silence and 10-symbol frame cap of `fast-transcript-blood`'s `blood/decoder.blood`/`tensors.cpp` (17b8094). This is a separate worker, not a benchmark of a new installed Fast Transcript build. Existing CLI baselines: Rust and Blood fixed 120 s, 2 s overlap, raw JSON, no diarization. Exact local binaries/model hashes are listed separately; source checkout alone is not a binary build attestation.

Apple M5 Max, 128 GiB; ORT 1.24.2 CPU, preprocessor/decoder 1 thread, encoder 10 threads. Canonical `unified-v2` inputs: 300.032 s PT lecture (human-reviewed model draft, 988 words) and 1139.110 s TED EN (publisher captions, 3106 words). Existing canonical partitions use minimum-energy 200-ms windows between 25–30 s; all PCM contiguous, no overlap or dropped samples; each source part SHA and sample count checked before measurement. Same prepared PCM in both sequential and batch arms; encoder per part, active lanes dynamically packed in one joint call, recurrent state accepted only on nonblank. No Metal kernel changes, no assumption of one physical weight read. Input preparation/download excluded. Three fresh processes per configuration, rotated order, `/usr/bin/time -l` wall and process peak RSS. WER normalization from canonical protocol; caption/reference agreement, not universal quality. Build and local test only; not a production path/PR.

| case | arm | wall s (median) | RTFx | peak RSS MiB | WER | decoder s | joint calls |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PT | Rust fixed | 7.98 | 37.60 | 3561 | 9.41% | — | — |
| PT | Blood fixed | 8.11 | 37.00 | 3974 | 8.81% | — | — |
| PT | quiet, serial | 6.87 | 43.67 | 2014 | 9.11% | 1.398 | 5676 |
| PT | quiet, 2 lanes | 6.45 | 46.52 | 2018 | 9.01% | 0.920 | 3124 |
| PT | quiet, 4 lanes | 6.24 | 48.08 | 2016 | 9.21% | 0.700 | 1586 |
| PT | quiet, 8 lanes | 6.20 | 48.39 | 2018 | 9.21% | 0.627 | 1071 |
| EN | quiet, serial | 24.80 | 45.93 | 2255 | 12.46% | 5.275 | 20377 |
| EN | quiet, 8 lanes | 21.77 | 52.32 | 2260 | 12.97% | 2.022 | 3243 |

24 valid trials. Batched decoder gain 2.23x PT / 2.61x EN, total 1.11x / 1.14x. EN wall 8-lane range 21.67–25.36 s; serial 24.78–26.37 s. Batch does not preserve exact token/timestamp outputs: PT 8 vs 1: 10/12 chunks exact tokens, 5/12 exact timestamps; EN 36/42 and 25/42. All three repetitions per decoder arm identical tokens/times. See `agreement.json`. Dynamic arithmetic/quantization may explain differences; not independently established. Memory gap vs fixed CLI includes shorter partition/implementation, not batching alone. Encoder dominates. Keep opt-in until wider WER/timestamp and boundary quality tests; no 3x full pipeline claim. Real installed CLI used only for fixed baseline; no native streaming changes/Metal proof or production merge.

## Reproduce
Use fresh temp directory and copy batch.cpp, prepare.py, run.py into it. Set `R=$HOME/code/PROJECTS/fast-transcript-blood/blood/build/onnxruntime-osx-arm64-1.24.2`; compile with `clang++ -O3 -std=c++17 -I"$R/include" batch.cpp -L"$R/lib" -lonnxruntime -Wl,-rpath,"$R/lib" -o batch`. Run `python3 prepare.py "$HOME/code/PROJECTS/fast-transcript/experiments/transcription_benchmarks/datasets/unified-v2" . pt-5min` and again `en-ted-ken-robinson` (run from absolute directory path or pass absolute output directory). Run `python3 run.py`, which expects those local checkout/Blood runtime/model paths; inspect JSONL (fresh directory to avoid appending repeated trials). Raw tokens/timestamps/PCM are generated in temp; aggregates and output hashes retained here, not the source audio or transcripts. Do not run concurrent CPU tasks while timing.
