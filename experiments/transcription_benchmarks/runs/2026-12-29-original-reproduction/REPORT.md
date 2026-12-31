# May 3 benchmark reproduction on M5 Max (partial)
Historical fscript commit 16e21bcd7e17ae7c02529cb3c5a800bbb06583b4, transcribe-rs 0.3.8, built release --locked --offline; current df7e20ee691a6b196728b964ab458431990eb2fc. Same local Parakeet ONNX INT8 weights in old/current. May source repository vtsd-fluxo-transcript and its experiments/parakeet_onnx_benchmarks/inprocess_results.csv and metrics_29m47_inprocess_chunked_2min_overlap2.json. May original 1787.54175s WAV not found; 57201414 bytes, historical original source audio.wav 343208098 bytes. README reports 13.38x and 13.06x (2min); internal speed definition excludes preprocessing/merge/I/O. Recovered earlier May external wall 141.46s (12.64x) for 29m47, 12.6679x timed internally. Do not conflate.
Current five-minute WAV SHA256 678582d568aade93a7a6b3803a89759aa8c124380d2c9dc961bb2e3c2e040ba1 (300.032s), same lecture; extracted first 120s (original 2min PCM not recovered, 0.51% disagreement with old Parakeet output for both fscript revisions). 2m is agreement, not human WER; 5m has human-reviewed model draft. 3 runs each, timed process wall including load, same 120s chunks/2s overlap. Memory from /usr/bin/time -l may not cover whole Python subprocess tree or GPU.
| 5min arm | wall s median | RTFx | WER |
|---|---:|---:|---:|
| May fscript INT8 |8.49|35.34|9.41%|
| Current fscript INT8 |8.42|35.63|9.41%|
| Current Redux MPS |5.33|56.29|7.89%|
| Current Ultra MPS |4.06|73.90|2.94%|
| Current Phonon MLX |7.51|39.95|16.0%|
| TinyASR full (separate run, same source) |1.72|174.44|8.30%|
| Parakeet ONNX quiet cuts B8 (separate run) |6.20|48.39|9.21%|

2min old 3.94s (30.46x), current 6.21s (19.32x), wide run variance (old 3.87..5.44, current 3.74..6.23), identical hashes. No established regression.


## 120-second matched matrix (39 trials; 36 successful, 3 MPS failures)
Same 120s prefix SHA256 f366e7bb2248ee83713f22856c9b2bd6daad51e5e29ee67835f93cc6b8bb3ef0. Batch and TinyASR use identical cropped quiet partitions; current/old use fixed chunks. External wall includes runtime startup, loading, inference and output. May speedups from original README have potentially different timing definitions and unverified original PCM identity; agreement is against 394-word original ASR, not human WER. Three output hashes identical across successful runs in each arm. CPU Whisper float32 and MPS float16 SDPA use adapted HF pipeline, not confirmed identical preexisting CLI.
| Arm | May M1 | M5 median wall | M5 RTFx | Disagreement | RSS MiB | Range s |
|---|---:|---:|---:|---:|---:|---:|
| may03-int8 | 13.06x | 6.07s | 19.77x | 0.51% | 3422 | 5.76–6.13 |
| current-int8 | — | 5.45s | 22.02x | 0.51% | 3424 | 3.64–5.81 |
| mlx-whisper-turbo | 5.25x | 4.96s | 24.19x | 11.42% | 1800 | 4.90–5.55 |
| mlx-parakeet-tuned | 4.92x | 4.99s | 24.05x | 5.33% | 1516 | 3.55–6.21 |
| mlx-parakeet-raw | 10.16x | 3.60s | 33.33x | 85.28% | 886 | 3.27–17.60 |
| whisper-large-v3-cpu | 0.30x | 201.90s | 0.59x | 7.87% | 18085 | 148.99–213.94 |
| whisper-large-v3-mps | 0.31x (fallback) | 0/3 valid | — | — | — | — |
| current-redux | — | 5.36s | 22.39x | 11.17% | 763 | 5.07–5.46 |
| current-ultra | — | 3.84s | 31.25x | 8.63% | 742 | 3.70–6.58 |
| current-phonon | — | 8.79s | 13.65x | 18.78% | 2948 | 8.30–8.92 |
| batch1 | — | 6.00s | 20.00x | 3.55% | 2019 | 3.21–6.48 |
| batch8 | — | 5.21s | 23.03x | 3.55% | 2017 | 2.89–5.51 |
| tinyasr | — | 1.23s | 97.56x | 11.42% | 235 | 0.81–1.24 |

MPS failed at beam-search logits processor sampled_tokens.tolist(), torch.AcceleratorError index out of bounds on all three attempts; no successful speed or accuracy to report. CPU times highly variable, 148.99–213.94s. Raw MLX first run 17.60s vs 3.27/3.60s thereafter; raw drift persists (85.28% disagreement). Tuned exact May config: 15s/5s overlap/250ms silence/auto_conf merge, parakeet-mlx 0.5.1, snapshot ed2b7e8c15f9aaa0b5772e2efb986255eaef7e15. MLX Whisper 0.4.3, MLX 0.33.0, whisper-large-v3-turbo a4aaeec0636e6fef84abdcbe3544cb2bf7e9f6fb; Torch 2.10.0 and Transformers 4.57.6, Whisper Large V3 06f233fe06e710322aca913c1bc4249a0d71fce1. Versions of May MLX/Transformers and original model revision not proven.

## Isolated paired retest (six additional successful trials)
Old 6.19s median (19.39x, range 5.73–6.40); current 5.72s (20.98x, range 5.66–6.28). Same exact output hash, 0.51% disagreement vs archived May ASR. The current code is 7.6% lower wall-time in this small paired run; 5min 8.49 vs 8.42s effectively tied. Timing varies substantially across sequential runs; no claim of stable 8% global improvement. New 2min table remains the 39-trial run; use isolated pair for CPU version comparison.
30min linear projections using 5min wall (not measurements): old INT8 50.94s, current INT8 50.52s, Redux 31.98s, Ultra 24.36s, Phonon 45.06s, batch8 37.20s, TinyASR 10.32s. Model load and segmentation effects make this only a rough projection. Original full WAV still missing, no synthetic repeated 30m substituted. No commit, release, app installation change or paid inference.

## Reproduce the prefix tests
Copy the two Python runners into a fresh work directory. Build the historical revision using the original lockfile (`git archive 16e21bcd7e17ae7c02529cb3c5a800bbb06583b4 | tar -x` in that directory, then `cargo build --release --locked`). Keep the matching current fscript binary and public model snapshots locally. The runners assume the Fast Transcript and historical vtsd-fluxo-transcript checkouts under `~/code/PROJECTS/` and the local model/runtime directories; adjust those paths if necessary. The archived two-minute ASR reference from the historical checkout is required but not redistributed here. Run `python3 compare_prefix.py > prefix-metrics.jsonl` in the work directory to prepare the 120-second prefix and repeat historical/current CLI measurements. Prepare the TinyASR and Parakeet batch workers/partitions following the sibling run reports. Set `TINYASR_BENCH_DIR` and `PARAKEET_BATCH_BENCH_DIR` to their respective absolute scratch directories. Use the pinned legacy model snapshots and isolated Python environments (`legacy-env` for MLX and `legacy-whisper-env` for Transformers) in the work directory, with dependencies/version details above. Run `python3 matched_2min.py may03-int8 current-int8 current-redux current-ultra current-phonon batch1 batch8 tinyasr mlx-parakeet-raw mlx-parakeet-tuned mlx-whisper-turbo whisper-large-v3-mps whisper-large-v3-cpu > matched2min.jsonl`. Run only one inference experiment at a time. Runners write transient PCM/transcripts to scratch; do not publish those files. These are research scripts, not production integrations.
