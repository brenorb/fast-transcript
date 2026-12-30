# Batch transcription on Apple M5 Max

Fresh CLI launches with cached local weights. Each row gives the median of three runs, with the full wall-time range. [Trial data](lanes.jsonl) includes text digests and error counts. Speed is audio duration divided by wall time. Higher speed and lower word error rate (WER) are better.

| Recording | Model | Lanes | Wall s | Range s | Speed | Load s | Transcribe s | Decoder s | Word errors | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| PT 5:00 | Parakeet INT8 CPU | original | 19.05 | 17.94–24.99 | 15.7× | 1.29 | 17.56 | unmeasured | 87 | 8.81% |
| PT 5:00 | Parakeet INT8 CPU | 1 | 16.01 | 15.86–20.38 | 18.7× | 1.20 | 14.65 | 2.80 | 90 | 9.11% |
| PT 5:00 | Parakeet INT8 CPU | 8 | 16.63 | 16.26–19.64 | 18.0× | 1.32 | 15.15 | 1.21 | 91 | 9.21% |
| EN 18:59 | Parakeet INT8 CPU | original | 81.02 | 66.32–94.34 | 14.1× | 1.51 | 79.02 | unmeasured | 317 | 10.21% |
| EN 18:59 | Parakeet INT8 CPU | 1 | 66.27 | 41.15–69.32 | 17.2× | 1.23 | 64.78 | 10.05 | 363 | 11.69% |
| EN 18:59 | Parakeet INT8 CPU | 8 | 65.04 | 61.21–75.21 | 17.5× | 1.34 | 62.85 | 3.94 | 367 | 11.82% |
| EN 18:59 | Whisper base.en Metal | 1 | 9.13 | 8.73–9.17 | 124.8× | 0.08 | 8.78 | 8.07 | 317 | 10.21% |
| EN 18:59 | Whisper base.en Metal | 8 | 3.40 | 2.40–3.96 | 335.3× | 0.06 | 3.18 | 2.10 | 318 | 10.24% |
| EN 18:59 | Whisper small.en Metal | 1 | 23.56 | 22.13–24.85 | 48.4× | 0.18 | 23.04 | 20.49 | 465 | 14.97% |
| EN 18:59 | Whisper small.en Metal | 8 | 10.07 | 9.96–10.54 | 113.1× | 0.18 | 9.51 | 5.10 | 251 | 8.08% |

For this English talk, choose **base.en with eight lanes** for speed. It was 2.69× faster than base.en with one lane and made one additional word error. **Small.en with eight lanes** gave the lowest WER. Its single-lane runs hit the 224-token limit in two windows every time, so the large accuracy change includes a decoding failure in that control. No other Whisper runs hit the limit. The text digest was stable across all three runs of every configuration.

Keep the original Parakeet settings for normal use. Eight lanes reduced median Parakeet decoder time by 57% in Portuguese and 61% in English against identical one-lane cuts. End-to-end differences between one and eight lanes were small compared with timing variation. Eight lanes made four additional word errors in Portuguese and 50 in English relative to the original CLI. Only Parakeet was tested in Portuguese.

## How to read the comparison

- The original executable was built from the clean local `rewrite/blood` checkout at `17b8094`. It uses 120 s chunks with 2 s overlap. The experimental Parakeet executable used the same model, 10 encoder threads, one decoder thread and identical quiet cuts in both lane modes. The CPU trials ran before adding the separate Metal dispatch. The decoder and adapter were unchanged for the final build.
- For Parakeet, compare 1 and 8 to isolate batching. The 12 Portuguese pieces needed 5,676 and 1,071 joint calls respectively. The 42 English pieces needed 20,377 and 3,243. The per-piece encoder dominates the total. Shorter context and different cuts can change words even with one lane. Parakeet keeps raw text for each batch, and its usual cleanup applies to the final transcript.
- Whisper uses a different model, GPU and partitioner. One lane uses sequential windows across the entire file. Eight lanes start at separate quiet boundaries. Differences include scheduling and context. The original [whisper.blood results](https://github.com/Heman10x-NGU/whisper.blood/tree/504c2b633eeab9fbd8d55aac74b3d63343b93179) use different recordings and hardware.
- The [Portuguese reference](../experiments/transcription_benchmarks/datasets/unified-v2/pt-5min.json) has 988 human-reviewed words over 300.032 s. The [English reference](../experiments/transcription_benchmarks/datasets/unified-v2/en-ted-ken-robinson.json) has 3,106 words over 1,139.11 s. Publisher-edited TED captions can diverge from verbatim speech. WER is word-level edit distance divided by reference length after lowercasing, removing Unicode punctuation and splitting on whitespace. This does not score punctuation, formatting or timestamp accuracy.
- Each fresh-process wall timer includes launch via macOS `/usr/bin/time -l`, model loading, FFmpeg, local inference, JSON stdout and exit. No diarization, build, downloads, scoring or warm model reuse. Load and transcribe are CLI counters. Transcribe includes the decoder and, for Metal, the WAV handoff and helper overhead outside model loading. Column medians are independent. Other work including CPU transcription ran on the Mac during testing. All trials are retained. Treat small differences and cross-device comparisons cautiously.

## Reproduce

From the Blood directory, keep the original executable beside its runtime in `build/baseline` before rebuilding. Supply the contiguous 16 kHz mono WAVs. The runner verifies every partition against the manifest hash and rotates the order on each trial.

```sh
./build.sh
./build-metal.sh base.en
./build-metal.sh small.en
bench=../experiments/transcription_benchmarks
suite=$bench/datasets/unified-v2
python3 bench_lanes.py "$suite/pt-5min.json" "$bench/audio/audio_5min_16k_mono.wav" --baseline build/baseline
python3 bench_lanes.py "$suite/en-ted-ken-robinson.json" "$suite/audio/ted-full.wav" --baseline build/baseline
for model in whisper-base.en whisper-small.en; do
    python3 bench_lanes.py "$suite/en-ted-ken-robinson.json" "$suite/audio/ted-full.wav" --model "$model"
done
```

## Regression checks

Blood check and lint were clean, 11 Blood tests passed, and all 10 CLI tests passed with real Parakeet and Metal weights enabled. The final executable reproduced the original Portuguese default text, segment timings and raw chunks, and the eight-lane benchmark build's text and segments. A separate Metal check extended the talk with its first 100 s, selected from 1.25 s, and verified two contiguous batches with a shared boundary at 1,197.17 s and a final end at 1,239.11 s. These measurements cover file transcription in the CLI. There was no desktop, live meeting or dictation benchmark.
