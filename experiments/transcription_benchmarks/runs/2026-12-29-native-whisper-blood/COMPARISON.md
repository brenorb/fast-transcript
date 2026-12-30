# Matched English prefix comparison — 118.1255 seconds

Same 302-word publisher caption reference, normalized identical input for all engines. Cold result: elapsed from spawn to the first complete result; warm result: elapsed from receiving the first complete result to receiving the second, on the same resident model. Where original CLI exists, its whole-process wall time is independently reported. Native Whisper.blood original whole-process wall vs resident harness cold/warm both measured. All models run locally, serially, three fresh processes each; existing filesystem cache, no model downloads in timing. The engines differ in internal chunking/cuts (batch and TinyASR inputs use the verified five quiet PCM parts); same audio samples, not identical model weights. WER is caption agreement, not a universal quality measure. The 39 comparator trials have 36 successful resident pairs; Blood fixed warm worker failed to build, but original CLI cold succeeded. Historical Large-v3 CPU/MPS and the Blood fixed resident retry remain pending; full-file results follow.

| Model | Cold result s | Warm result s | Original CLI wall s | Cold WER | Warm WER | Valid pairs |
|---|---:|---:|---:|---:|---:|---:|
| whisper.blood-base.en 1 lanes | 0.661 | 0.596 | 0.663 | 8.940% | 8.940% | 3/3 |
| whisper.blood-base.en 8 lanes | 0.366 | 0.300 | 0.376 | 10.596% | 10.596% | 3/3 |
| whisper.blood-small.en 1 lanes | 1.342 | 1.216 | 1.344 | 5.629% | 5.629% | 3/3 |
| whisper.blood-small.en 8 lanes | 0.795 | 0.696 | 0.802 | 5.298% | 5.298% | 3/3 |
| old-int8 | 5.493 | 4.628 | 6.052 | 8.278% | 8.278% | 3/3 |
| current-int8 | 5.633 | 4.679 | 5.051 | 8.278% | 8.278% | 3/3 |
| blood-fixed | — | — | 5.653 | 8.278% | — | 0/3 |
| batch1 | 5.588 | 3.675 | — | 14.570% | 14.570% | 3/3 |
| batch8 | 4.631 | 3.550 | — | 14.570% | 14.570% | 3/3 |
| redux | 4.673 | 0.817 | 4.603 | 12.252% | 12.252% | 3/3 |
| ultra | 3.954 | 0.528 | 3.827 | 10.596% | 10.596% | 3/3 |
| phonon | 7.904 | 0.285 | 8.800 | 13.576% | 13.576% | 3/3 |
| tinyasr-common | 1.687 | 1.517 | — | 9.603% | 9.603% | 3/3 |
| tinyasr-en | 2.258 | 1.881 | — | 7.285% | 7.285% | 3/3 |
| mlx-parakeet-raw | 1.857 | 0.903 | — | 9.603% | 9.603% | 3/3 |
| mlx-parakeet-tuned | 3.310 | 2.406 | — | 13.576% | 13.576% | 3/3 |
| mlx-whisper-turbo | 8.313 | 8.209 | — | 7.285% | 7.285% | 3/3 |

Reproduction: copy all comparison scripts into the native scratch directory (see REPORT.md) and configure the three environment variables HISTORICAL_FSCRIPT_DIR, TINYASR_BENCH_DIR and PARAKEET_BATCH_BENCH_DIR with absolute scratch paths from corresponding runs. The historical and current Rust resident workers use the same pinned transcribe-rs 0.3.8 example benchmark_asr_onnx; build each checkout. The modified TinyASR C and batch C++ workers retain exactly the loaded sessions and recreate inference state on the second pass; compile as described in respective sibling run reports. Legacy Python pairs use pinned local virtual environments; the historical MLX harness is reused with a model-only cache, and Whisper Turbo uses MLX Whisper ModelHolder. The SDKs use the canonical benchmark_asr.py --worker, which loads once and repeats. Run compare_pairs.py prefix 3 with the above comparator arm identifiers under legacy-env/bin/python, with rapidfuzz installed. All result text/PCM must stay in scratch.


## Full English recording — 1139.110 seconds (18m59s)

Same 3106-word reference and same audio samples; quiet-cut workers use 42 verified PCM parts. All 27 full comparator trials recorded, of which 24 resident pairs succeeded. Blood fixed original CLI succeeded but its resident worker was unavailable (three failed pairs retained). Independent CLI and resident workers may use different chunking, so their WER or latency need not coincide. No assumption of constant thermal or background load; medians represent these observed runs.

| Model | Cold result s | Warm result s | Original CLI wall s | Cold WER | Warm WER | Valid pairs |
|---|---:|---:|---:|---:|---:|---:|
| whisper.blood-base.en 1 lanes | 9.740 | 8.673 | 8.667 | 10.206% | 10.206% | 3/3 |
| whisper.blood-base.en 8 lanes | 4.181 | 3.523 | 3.184 | 10.238% | 10.238% | 3/3 |
| whisper.blood-small.en 1 lanes | 23.255 | 25.130 | 24.221 | 14.971% | 14.971% | 3/3 |
| whisper.blood-small.en 8 lanes | 13.843 | 14.547 | 13.943 | 8.081% | 8.081% | 3/3 |
| current-int8 | 35.465 | 38.807 | 50.062 | 12.460% | 12.460% | 3/3 |
| blood-fixed | — | — | 50.774 | 10.270% | — | 0/3 |
| batch1 | 39.550 | 37.037 | — | 12.460% | 12.460% | 3/3 |
| batch8 | 36.785 | 33.008 | — | 12.975% | 12.975% | 3/3 |
| redux | 16.765 | 10.090 | 22.210 | 12.106% | 12.106% | 3/3 |
| ultra | 17.483 | 9.532 | 16.690 | 9.723% | 9.723% | 3/3 |
| phonon | 13.738 | 5.733 | 13.307 | 12.556% | 12.556% | 3/3 |
| tinyasr-common | 11.096 | 11.472 | — | 9.948% | 9.948% | 3/3 |
| tinyasr-en | 14.358 | 13.989 | — | 8.049% | 8.049% | 3/3 |

Full-file comparator commands: `compare_pairs.py full 3 current-int8 blood-fixed redux ultra phonon batch1 batch8 tinyasr-common tinyasr-en`. The older INT8 and three legacy MLX arms were measured on the common prefix only.

Pending: Blood fixed resident harness retry and historical Whisper Large-v3 CPU/MPS prefix.
