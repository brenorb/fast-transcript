# Live speech trials on Apple M5 Max

**Decision** Keep the normal draft schedule. Buffering file writes reduced median warm Ultra call times in these runs. The early schedule sometimes helped the age of the latest caption but did not consistently improve first text, finishing time or accuracy. Speech model choice alone did not fix missed speaker labels. See the [file and dictation timings](roadmap-performance.md) for the separate transfer experiment.

On noisy overlap the unbuffered comparison produced 7.6% cpWER twice. The buffered process produced 14.4% and 20.3%, leaving different passages unlabeled. The WAV data is byte-identical for a given input, but the availability of revised speaker turns can change the recognition windows. These trials do not establish a cause. The app keeps buffered transfer for files and dictation and leaves it experimental in meetings. A fresh run of the 1.3.0 default reproduced 7.6% cpWER with every word labeled.

## End-to-end meeting results

macOS 27.0.1 arm64, release CLI, local Core ML speaker worker, cached models. Ultra uses Photon on MPS. INT8 uses Parakeet v3 ONNX on CPU. Each row starts a fresh process with paced WAV files on both channels. There is no live microphone or screen capture in these measurements. Compilation and downloads are excluded. System load and filesystem caches varied. The first clip begins with several seconds of silence. This is a test of time since launch, not time since the first spoken word.

* **1.2.0** is the installed app. **Rebuilt** uses the pre-buffer build with its normal schedule. **Early** uses that executable with the first attempt at one second and up to eight seconds of catch-up during live processing. **Buffered** uses the normal schedule with buffered PCM transfer. INT8 normal and early use the same comparison build. Separate runs can choose different recognition boundaries. Compare repetitions before drawing causal conclusions.
* First measures launch to visible words. Ready measures observed model readiness after launch. Load uses the speech engine counter. Warm is the median recognition call after the first in that loaded engine, including transfer. Age is the 95th percentile time since capture started minus the advancing latest cue end, measured on receipt of updates before stop. This is a coarse proxy for lag. Stop runs to completed results. All times are seconds.
* WER counts normalized word edits divided by reference words. Simultaneous speech has no single word order. cpWER minimizes word edits after grouping by speaker and matching anonymous identities, including an unknown bucket. It includes recognition errors and cannot isolate speaker confusion. Labeled is the fraction of output words with any speaker label. N counts distinct named speakers. No pure diarization error rate is claimed.

| Case | Model | Build | First | Ready | Load | Warm | Age | Stop | WER | cpWER | Labeled | N |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| alternating | INT8 | Normal | 6.39 | 0.75 | 0.70 | 0.20 | 3.64 | 1.83 | 5.1% | 16.9% | 93.3% | 2 |
| alternating | INT8 | Early | 6.45 | 0.75 | 0.70 | 0.16 | 2.39 | 1.43 | 5.1% | 16.9% | 93.3% | 2 |
| alternating | Ultra | 1.2.0 | 10.20 | 3.56 | 2.39 | 0.53 | 4.85 | 1.94 | 6.8% | 18.6% | 93.5% | 2 |
| alternating | Ultra | Rebuilt | 7.63 | 3.35 | 2.36 | 1.30 | 7.61 | 6.02 | 5.9% | 17.8% | 93.5% | 2 |
| alternating | Ultra | Early | 6.53 | 3.15 | 1.90 | 0.45 | 2.17 | 1.92 | 5.9% | 17.8% | 93.5% | 2 |
| alternating | Ultra | Buffered | 5.29 | 2.71 | 2.14 | 0.20 | 1.65 | 1.07 | 5.9% | 17.8% | 93.5% | 2 |
| echo | Ultra | 1.2.0 | 5.58 | 2.90 | 2.11 | 0.54 | 2.74 | 3.02 | 6.8% | 18.6% | 93.5% | 2 |
| echo | Ultra | Early | 6.32 | 2.76 | 1.99 | 0.44 | 2.09 | 2.17 | 5.9% | 17.8% | 93.5% | 2 |
| echo | Ultra | Buffered | 5.20 | 2.11 | 1.55 | 0.20 | 1.66 | 1.01 | 6.8% | 18.6% | 93.5% | 2 |
| noisy-overlap | INT8 | Normal | 6.39 | 0.75 | 0.71 | 0.18 | 2.45 | 1.56 | — | 8.5% | 100.0% | 2 |
| noisy-overlap | INT8 | Early | 5.55 | 0.74 | 0.70 | 0.18 | 2.44 | 2.22 | — | 8.5% | 100.0% | 2 |
| noisy-overlap | Ultra | Rebuilt | 8.09 | 3.62 | 2.47 | 0.75 | 5.04 | 4.03 | — | 7.6% | 100.0% | 2 |
| noisy-overlap | Ultra | Early | 6.33 | 3.63 | 2.48 | 0.65 | 3.67 | 2.74 | — | 7.6% | 100.0% | 2 |
| noisy-overlap | Ultra | Buffered | 5.34 | 2.83 | 1.91 | 0.21 | 1.49 | 1.70 | — | 14.4% | 95.8% | 2 |
| noisy-overlap | Ultra | Buffered repeat | 6.52 | 2.28 | 1.61 | 0.32 | 3.96 | 1.73 | — | 20.3% | 93.3% | 2 |
| noisy-overlap | Ultra | Rebuilt repeat | 7.24 | 3.76 | 2.23 | 0.54 | 2.82 | 3.22 | — | 7.6% | 100.0% | 2 |
| noisy-overlap | Ultra | 1.3.0 default | 6.26 | 2.89 | 1.79 | 0.61 | 3.16 | 4.04 | — | 7.6% | 100.0% | 2 |
| overlap | INT8 | Normal | 6.48 | 0.74 | 0.70 | 0.21 | 3.62 | 1.03 | — | 41.5% | 81.5% | 2 |
| overlap | INT8 | Early | 6.48 | 0.75 | 0.71 | 0.19 | 2.88 | 1.15 | — | 41.5% | 81.5% | 2 |
| overlap | Ultra | 1.2.0 | 5.56 | 4.05 | 3.03 | 0.53 | 3.24 | 1.20 | — | 40.7% | 82.1% | 2 |
| overlap | Ultra | Early | 6.21 | 2.62 | 1.86 | 0.40 | 3.16 | 1.94 | — | 17.8% | 94.3% | 2 |
| overlap | Ultra | Buffered | 5.34 | 2.08 | 1.53 | 0.20 | 2.21 | 1.64 | — | 40.7% | 82.1% | 2 |
| three-voices | Ultra | 1.2.0 | 5.54 | 3.11 | 2.16 | 0.46 | 1.95 | 1.57 | 3.0% | 33.1% | 79.9% | 3 |
| three-voices | Ultra | Early | 6.19 | 2.64 | 1.86 | 0.45 | 2.97 | 3.56 | 3.0% | 11.4% | 95.3% | 3 |
| three-voices | Ultra | Buffered | 7.53 | 5.87 | 3.42 | 0.23 | 1.28 | 1.23 | 3.0% | 33.1% | 79.9% | 3 |

## Known voices and overlap

The public Portuguese 37-word clip supplies the microphone voice. The public JFK recording and two LibriSpeech utterances by reader 2277 supply remote voices. The references specify whole utterances, their track and their order. Echo adds the system track to the microphone at 35% gain after 150 ms. Overlap starts the next utterance two seconds early. Noisy overlap adds independent seeded Gaussian noise at a 12 dB signal-to-noise ratio per full track, including silence. The three-voice case alternates two distinct remote voices with the local speaker. This tests cross-track interruptions. It cannot stand in for two remote people talking on the same channel in a real room.

A separate replay of the buffered three-voice system track returned the correct dominant remote voice pattern A, B, B, A both before and after offline refinement. The anonymous numbers switched between passes. Despite separating those voices, the full app left about a fifth of words unlabeled. One passage began 142 ms before the speaker activity. The strict assignment rule withholds an entire record when any cue includes an uncertain boundary.

## Repeat locally

Build a release executable with its matching FastTranscriptSpeakers helper beside it. Pre-cache the selected model and the speaker assets, then use an unused output directory each time. Add --fast-draft for the experimental live schedule (FSCRIPT_FAST_DRAFT=1). To test buffered meeting transfer separately add --buffer-meetings (FSCRIPT_BUFFER_MEETINGS=1). Saved replays keep their normal draft schedule. Use --model parakeet-v3-int8 for the CPU comparison.

```sh
python3 scripts/benchmark_meeting_pipeline.py --binary target/release/fscript \
  --output-dir target/live-trial --speaker-model-dir target/speaker-models \
  --case alternating --case echo --case overlap --case noisy-overlap --case three-voices
```

## Speaker timing experiment

This offline comparison keeps the same recognized words from the buffered runs. It replays the exact recorded system channel through the same local worker in isolation. It considers only unlabeled passages unambiguously on that channel. It requires one voice, at least 60% activity, at most 250 ms of leading and 750 ms of trailing silence, no internal gap above 1.8 seconds and an unambiguous mapping to an existing speaker. It never alters the stored transcript. Each pair shows original → experiment.

| Case | Word errors including speaker grouping | cpWER | Labeled words |
|---|---:|---:|---:|
| alternating | 21 → 7 | 17.8% → 5.9% | 93.5% → 100.0% |
| echo | 22 → 8 | 18.6% → 6.8% | 93.5% → 100.0% |
| overlap | 48 → 21 | 40.7% → 17.8% | 82.1% → 94.3% |
| three-voices | 55 → 49 | 33.1% → 29.5% | 79.9% → 84.6% |
| noisy-overlap | 17 → 7 | 14.4% → 5.9% | 95.8% → 100.0% |

These thresholds were chosen after inspecting these examples. The gains are exploratory. Test independent speaker-labeled room recordings and simultaneous remote voices before enabling any fallback. The app still leaves uncertain labels blank. The speech recognition comparison above used two models with one speaker worker. This trial compared label assignment on that worker, without replacing its model.

Run this after the previous command with --buffer-meetings to reproduce the trial conditions.

```sh
python3 scripts/benchmark_speaker_edges.py --binary target/release/FastTranscriptSpeakers \
  --model-dir target/speaker-models --benchmark target/live-trial
```
