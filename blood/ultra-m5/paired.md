# Ultra and Whisper.blood on the same Apple M5 Max

Ultra Q4 with four-band attention finished first against Whisper.blood base.en in all six paired TED rounds. It took 17% less time at the median, used 19% less peak physical memory and made 33 fewer word edits against the captions. Whisper.blood small.en made 34 fewer edits than Ultra Q4. These results apply to this M5 Max. In the [matching M1 session](../ultra-m1/paired.md), base.en won on speed.

## Fresh processes

[All 68 CLI runs](paired.jsonl) on 2026-12-30, 06:00:27–06:04:08 UTC−03:00, Apple M5 Max, 128 GiB, macOS 27.0.1. Use [the measured revision](https://github.com/brenorb/fast-transcript/commit/5409536d103d33b971d964fa67896d07b0b0e77d) and [the balanced replay](../ultra-m1/README.md#repeat-with-the-new-q4-schedules-on-the-same-m1) with `--device 'Apple M5 Max'` and the original M5 Max Q4 v2 file starting with `b24732312c70`. The [runner](../bench_paired.py) rotates each model through each launch position exactly once. Every configuration ran on JFK before measurement. Background load and power settings were not logged. Timing varies substantially across launches. The first stock TED run took 1.565 s and is included.

| Audio | Model | Wall s (range) | Speed | Peak MiB | CPU s | Edits (WER) | Wins vs stock Q4 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| TED | Ultra Q4 bands | 2.633 (2.493–2.833) | 432.7× | 580.0 | 0.642 | 285 (9.18%) | 5/6 |
| TED | Ultra Q4 compact | 2.639 (2.500–2.828) | 431.9× | 590.4 | 0.616 | 285 (9.18%) | 5/6 |
| TED | Ultra FP16 | 2.774 (2.465–3.415) | 410.7× | 2168.7 | 0.630 | 304 (9.79%) | 4/6 |
| TED | Ultra Q4 stock | 2.784 (1.565–2.915) | 409.2× | 574.7 | 0.626 | 285 (9.18%) | — |
| TED | Whisper.blood base.en | 3.178 (3.030–3.370) | 358.6× | 714.4 | 0.748 | 318 (10.24%) | 0/6 |
| TED | Whisper.blood small.en | 10.028 (9.816–10.150) | 113.6× | 1466.0 | 0.881 | 251 (8.08%) | 0/6 |
| PT 5 min | Ultra FP16 | 0.716 (0.685–0.756) | 419.2× | 1922.5 | 0.216 | 40 (4.05%) | 4/4 |
| PT 5 min | Ultra Q4 bands | 0.787 (0.743–0.812) | 381.5× | 540.3 | 0.236 | 38 (3.85%) | 4/4 |
| PT 5 min | Ultra Q4 compact | 0.800 (0.796–0.863) | 375.0× | 547.0 | 0.235 | 38 (3.85%) | 4/4 |
| PT 5 min | Ultra Q4 stock | 0.860 (0.836–0.894) | 348.8× | 524.9 | 0.230 | 38 (3.85%) | — |
| Lecture | Ultra FP16 | 3.633 (3.582–3.684) | 492.1× | 2192.2 | 0.924 | — | 4/4 |
| Lecture | Ultra Q4 bands | 3.640 (3.550–3.729) | 491.1× | 625.3 | 0.912 | — | 4/4 |
| Lecture | Ultra Q4 compact | 3.733 (3.706–3.761) | 478.9× | 633.7 | 0.905 | — | 4/4 |
| Lecture | Ultra Q4 stock | 3.901 (3.851–4.106) | 458.3× | 644.7 | 0.912 | — | — |

Each column reports its own median except ranges and paired wins. Eight lanes, cached weights, no diarization. Wall time includes the sampler, startup, loading, audio handling, inference, JSON output and teardown. Scoring, compilation and model conversion are excluded. Peak sums simultaneous physical footprints across the process tree. Sampling can miss short peaks and excludes some GPU allocations. CPU seconds sum user and system time. This build reports separate encoder time for Ultra only.

TED uses 3,106 edited caption words. The reviewed Portuguese excerpt has 988 words. The full Cozinha de Pedra lecture lasts 1,787.58825 s and lacks a reviewed reference. Every configuration matched its own same-device control. Both opt-in schedules preserved stock Q4 text, segment timestamps and decoder counts on all three recordings. Compact and bands had nearly identical median TED times. Both increased peak footprint on the reviewed excerpt. The default remains unchanged.

## Resident checks

[64 separate trials](paired-resident.jsonl) used the same worker, the first eight lanes on each verified excerpt, one warmup pair and eight measured pairs per comparison. Follow the [resident commands](../ultra-bands.md#reproduce) with both `--compact` and `--bands` separately. Values are stock → candidate medians. All valid frame hashes and decoder trace hashes matched within each recording. These MLX allocator peaks are separate from the CLI process measurements.

| Input | Schedule | Encoder s | MLX peak MiB |
| --- | --- | ---: | ---: |
| TED | compact | 0.440 → 0.430 | 545.5 → 581.0 |
| TED | bands | 0.427 → 0.377 | 545.5 → 568.0 |
| PT 5 min | compact | 0.476 → 0.409 | 537.6 → 571.2 |
| PT 5 min | bands | 0.482 → 0.386 | 537.6 → 566.5 |
