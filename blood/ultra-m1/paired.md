# One M1 session with both Whisper.blood controls

Whisper.blood base.en won all six TED rounds. It took 8.456 s against 13.204 s for the fastest Ultra configuration, FP16. Whisper.blood small.en had the lowest word error rate at 8.15%. For the full 29:47 Portuguese lecture, FP16 took 19.821 s. Compact Q4 needed 1.655 s more and used about 77% less peak memory.

## Full CLI

[All 68 launches](paired.jsonl) ran on the same 16 GiB Apple M1, macOS 26.2, on 2026-12-30 from 06:43:54 to 07:00:05 UTC−03:00 at [5409536](https://github.com/brenorb/fast-transcript/commit/5409536d103d33b971d964fa67896d07b0b0e77d). AC power, Low Power Mode off. The one-minute load average was 2.37 before warmup and 3.14 at the end. A background desktop app was using about 125% CPU in the initial snapshot. All four lecture runs in round three were slower than their respective medians. All rounds are included.

| Recording | Model | Wall s (range) | Speed | Peak MiB | WER | Wins vs Q4 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| TED | Whisper.blood base.en | 8.456 (8.436–8.720) | 134.7× | 575.5 | 10.24% | 6/6 |
| TED | Ultra FP16 | 13.204 (13.127–13.267) | 86.3× | 2070.0 | 9.76% | 6/6 |
| TED | Q4 bands | 13.830 (13.767–13.973) | 82.4× | 446.2 | 9.14% | 6/6 |
| TED | Q4 compact | 13.874 (13.798–14.322) | 82.1× | 451.0 | 9.14% | 6/6 |
| TED | Q4 stock | 14.858 (14.782–14.929) | 76.7× | 434.5 | 9.14% | — |
| TED | Whisper.blood small.en | 26.842 (26.725–26.886) | 42.4× | 1341.2 | 8.15% | 0/6 |
| PT 5 min | Ultra FP16 | 3.911 (3.865–4.039) | 76.7× | 2046.7 | 4.15% | 4/4 |
| PT 5 min | Q4 bands | 4.152 (4.134–4.171) | 72.3× | 404.5 | 3.74% | 4/4 |
| PT 5 min | Q4 compact | 4.175 (4.153–4.197) | 71.9× | 409.5 | 3.74% | 4/4 |
| PT 5 min | Q4 stock | 4.327 (4.298–4.343) | 69.3× | 380.2 | 3.74% | — |
| Lecture | Ultra FP16 | 19.821 (19.788–22.310) | 90.2× | 2093.3 | — | 4/4 |
| Lecture | Q4 compact | 21.476 (21.435–23.226) | 83.2× | 488.7 | — | 4/4 |
| Lecture | Q4 bands | 21.834 (21.379–23.074) | 81.9× | 478.3 | — | 4/4 |
| Lecture | Q4 stock | 22.793 (22.743–23.849) | 78.4× | 466.4 | — | — |

Each numeric column reports its own median. Wall time includes startup, audio handling, inference and teardown. Peak is the sampled simultaneous physical footprint of the process tree. Wins compare each launch with stock Q4 in the same round. The [balanced order and reproduction steps](README.md#repeat-with-the-new-q4-schedules-on-the-same-m1) use eight lanes, offline weights and no diarization. The English-only Whisper models ran on TED. The full lecture has no reviewed reference.

Both Q4 experiments beat stock in all 14 pairs each. Bands reduced median TED wall time by 6.9%, with the encoder falling from 13.665 to 12.697 s. Compact reduced lecture wall time by 5.8%. Bands won four of six TED pairs against compact and split the lecture pairs 2–2. Both cost memory over stock. Keep the default unchanged.

All 68 results matched the [original M1 controls](trials.jsonl) for each model, including text, timed segments and decoder counts. The Q4 experiments used the same M1 weights as stock. For a separate M5 Max series see the [three Q4 schedules](../ultra-bands.md#m5-max-results). That series used a different run order and no Whisper controls.

## Resident Q4 checks

The [64 resident measurements](paired-resident.jsonl) use the first eight verified lanes per recording, a warmup pair and eight measured pairs per mode. For each candidate, the two values below are its own stock control followed by the candidate. All valid encoder frame hashes and decoder trace hashes matched for each recording across both experiments. These checks cover 220.86 s of TED and 213.85 s of Portuguese. MLX allocator peaks and CLI process-tree peaks measure different things.

| Input | Experiment | Encoder s | MLX peak MiB |
| --- | --- | ---: | ---: |
| TED | compact | 2.622 → 2.461 | 545.5 → 581.0 |
| TED | bands | 2.673 → 2.470 | 545.5 → 568.0 |
| PT 5 min | compact | 2.536 → 2.387 | 537.6 → 571.2 |
| PT 5 min | bands | 2.525 → 2.379 | 537.6 → 566.5 |

Run the two resident commands in [the reproduction steps](../ultra-bands.md#reproduce) with each of `--compact` and `--bands`. The resident file adds the measured commit, experiment name and start and finish times of each 16-row invocation. The [integrity tests](../test_ultra_results.py) validate the recorded order, build, weights, outputs and trace equality. This session uses the six-model CLI design. It does not include the separate wide-only schedule.
