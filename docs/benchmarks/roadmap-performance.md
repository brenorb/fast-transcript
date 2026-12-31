# Local transcription and dictation measurements

On an Apple M5 Max, macOS 27.0.1 arm64, the largest avoidable delay was writing audio to the worker. A process sample during the long talk showed individual sample writes. The new 64 KiB buffer keeps the same PCM16 data. A regression checks every possible sample and the short final block. Timings below are single local observations with uncontrolled system load and filesystem cache. They exclude compilation, downloads and scoring. They do not predict performance on an M1.

## Original-language captions

Each cell gives **before → buffered**. Each file started a separate release process with cached Parakeet Ultra (Photon, MPS, revision 510e6f5). Process time includes startup, audio preparation, model load, recognition and output. Load and recognition use engine counters. Recognition includes worker transfer and all windows, both first and subsequent, so it cannot isolate accelerator time. These runs had diarization off.

| Source | Audio s | Process s | Load s | Recognition s | Caption edits / words | Disagreement |
|---|---:|---:|---:|---:|---:|---:|
| TED | 1139.11 | 96.597 → 29.824 | 2.365 → 3.099 | 93.118 → 24.435 | 279 / 3106 | 8.98% |
| 01-apresentacao | 34.00 | 5.485 → 4.727 | 2.355 → 2.195 | 1.994 → 1.330 | 18 / 119 | 15.13% |
| 02-perguntas-respostas | 148.00 | 8.430 → 5.723 | 1.386 → 1.917 | 6.309 → 2.960 | 67 / 464 | 14.44% |
| 03-futebol-risadas | 100.00 | 10.180 → 4.762 | 3.412 → 1.954 | 5.953 → 1.968 | 63 / 305 | 20.66% |
| 04-despedida | 165.00 | 12.845 → 6.857 | 1.880 → 2.219 | 10.110 → 3.754 | 113 / 463 | 24.41% |

Edit counts matched in every pair. Counts alone cannot prove identical words. The [TED talk](https://www.youtube.com/watch?v=iG9CE55wbtY&t=26s) uses edited English captions from 26.603 to 1165.713 seconds. The [Flow interview](https://www.youtube.com/watch?v=OAu9KJFbMhU) uses automatic Portuguese captions at 69, 1508, 3925 and 5626 seconds, including laughter in clip 03. Both came from existing local fixtures. A human may shorten captions and automatic captions can be wrong. Use this comparison to catch regressions. Translations, speaker accuracy and true speech error require separate references.

## Hold to dictate

Same device and engine. An 11-second public JFK fixture plays at recording speed. Each row starts a new control process. The first recording loads the model, the following two reuse it. Loading during recording overlaps the hold. Release means sending stop. Saved means receiving the completed result with its saved path. This excludes delivery to another app, physical key handling, microphone latency and process startup. All 12 text hashes matched.

| Worker | Load policy | First load s | First recognition s | First release → saved s | Warm recognition s, clips 2 / 3 | Warm release → saved s, clips 2 / 3 |
|---|---|---:|---:|---:|---:|---:|
| Original | --defer-model | 2.074 | 0.634 | 3.499 | 0.476 / 0.506 | 0.523 / 0.549 |
| Original | --warm-on-start | 1.838 | 0.909 | 0.956 | 0.498 / 0.509 | 0.539 / 0.552 |
| Buffered | --defer-model | 1.843 | 0.441 | 3.004 | 0.084 / 0.090 | 0.127 / 0.135 |
| Buffered | --warm-on-start | 1.905 | 0.489 | 0.537 | 0.081 / 0.081 | 0.125 / 0.126 |

## Repeat locally

Use matching cached models, the unified-v2 TED fixture and optionally prepared Flow clips with their nonrolling VTT and cases.json. No media is downloaded by the measurement scripts. Omit --flow for TED alone. To compare revisions, build each one separately and pass its executable.

```sh
cargo build --locked --release
python3 scripts/benchmark_caption_agreement.py --binary target/release/fscript \
  --flow experiments/transcription_benchmarks/runs/2026-10-28-flow-podcast
python3 scripts/benchmark_dictation.py --binary target/release/fscript --model parakeet-ultra
```
