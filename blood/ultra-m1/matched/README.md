# Matched M1 replay of the M5 Max experiments

On TED, both changes won all six M1 pairs. Feeding eight rows to the FP16 encoder reduced median wall time from 13.005 to 12.448 s. Increasing the Q4 v2 cache to 128 MiB reduced it from 14.739 to 14.409 s. Both raised peak memory. Neither change reached the 8.48 s Whisper.blood base.en median from the [earlier M1 series](../README.md). Whisper was timed separately as a helper in this replay.

## Full CLI

The [72 M1 runs](ab.jsonl) replay the [72 M5 Max runs](../../ultra-m5/ab.jsonl) using the [same runner and order](../../ultra-m5/README.md). Both hosts used [1a7dfef](https://github.com/brenorb/fast-transcript/commit/1a7dfef8fb96a6a536a4e82e8cb0cea795602425) for the CLI and [23ea3e4](https://github.com/brenorb/fast-transcript/commit/23ea3e4dd8e663dba57554cb3d1c6f5c3f2f0593) for the experiment scripts and template. The added candidate_commit field identifies those scripts. The M1 ran on AC power with 16 GiB and macOS 26.2 on 2026-12-30. The M5 Max ran macOS 27.0.1. Each audio had six rounds reversing order on even rounds, eight decoder lanes and no diarization.

| Audio | Mode | M1 wall s (range) | M5 Max wall s (range) | Speed M1 / M5 Max | Peak MiB M1 / M5 Max | Paired wins M1 / M5 Max |
|---|---|---:|---:|---:|---:|---:|
| TED | FP16 stock | 13.005 (12.96–13.46) | 2.695 (2.45–3.82) | 87.6× / 422.7× | 2067.9 / 2000.8 | — |
| TED | FP16 batch8 | 12.448 (12.42–12.52) | 2.437 (2.29–3.02) | 91.5× / 467.4× | 2139.0 / 2291.5 | 6/6 / 4/6 |
| TED | Q4 stock | 14.739 (14.68–14.83) | 2.990 (2.91–3.26) | 77.3× / 381.0× | 461.6 / 581.2 | — |
| TED | Q4 cache128 | 14.409 (14.26–14.64) | 2.771 (2.34–3.09) | 79.1× / 411.1× | 554.0 / 668.8 | 6/6 / 5/6 |
| Lecture | FP16 stock | 19.836 (19.52–22.74) | 4.127 (3.81–4.35) | 90.1× / 433.2× | 2092.3 / 1992.9 | — |
| Lecture | FP16 batch8 | 20.202 (18.83–21.95) | 3.864 (3.61–4.14) | 88.6× / 462.7× | 2184.4 / 2298.6 | 5/6 / 6/6 |
| Lecture | Q4 stock | 23.376 (22.31–26.31) | 4.762 (4.33–4.87) | 76.5× / 375.4× | 488.2 / 594.3 | — |
| Lecture | Q4 cache128 | 22.960 (21.66–26.59) | 4.324 (4.17–4.53) | 77.9× / 413.4× | 568.1 / 709.3 | 4/6 / 4/6 |
| PT 5 min | FP16 stock | 3.813 (3.77–4.11) | 0.960 (0.74–1.01) | 78.7× / 312.5× | 2044.6 / 1908.1 | — |
| PT 5 min | FP16 batch8 | 3.717 (3.66–3.80) | 0.880 (0.62–0.99) | 80.7× / 341.1× | 2088.8 / 2111.5 | 6/6 / 4/6 |
| PT 5 min | Q4 stock | 4.250 (4.24–4.33) | 0.969 (0.86–1.31) | 70.6× / 309.8× | 400.3 / 523.0 | — |
| PT 5 min | Q4 cache128 | 4.024 (3.99–4.07) | 0.957 (0.90–1.33) | 74.6× / 313.8× | 472.2 / 613.8 | 6/6 / 4/6 |

Each column reports its own median. Peak is the simultaneous process-tree physical footprint sampled every 2–3 ms. Wins compare wall time within one chip, recording, round and precision. Stock uses a 4 + 4 encoder split and the stock Q4 cache is 32 MiB. Batch8 changes only the FP16 split threshold. Cache128 changes only the Q4 cache. Load varied across trials. These results leave both settings experimental.

On the M1 lecture, FP16 batch8 won five of six pairs with a median paired saving of 0.674 s. Yet the separate wall medians moved from 19.836 to 20.202 s. The median of within-round differences and the difference of the two medians can disagree. The paired change ranged from 1.057 s slower to 0.980 s faster. This is a mixed result, especially given the extra memory. Q4 cache128 won four of six lecture pairs and raised median peak footprint by 80 MiB.

## Output and weight checks

All M1 text and segment hashes matched the [M1 controls](../trials.jsonl) and the local stock run for each precision. On TED, FP16 made 303 errors and Q4 made 284. On the reviewed Portuguese excerpt the counts were 41 and 37. The full lecture has no reviewed WER. The raw match_text and match_segments flags compare with historical **M5 Max** outputs. A false flag by itself does not indicate a regression on the M1.

The WAVs, worker scripts, original FP16 snapshot and Whisper base.en weights have matching SHA-256 values across hosts. The locally packed Q4 files differ (M1 `e991a3240720`, M5 Max `b24732312c70`). Both use the same v2 converter and upstream revision. The [tensor comparison](../../../HANDOFF.md#m5-max--m1--q4-tensor-comparison) localized the difference to the precomputed `position` tensor. All other 1,041 tensor records match. Compare Q4 output within each machine.

## Whisper and resident Ultra

The [Whisper probe](whisper.jsonl) ran the base.en helper directly three times after warmup. Its encoder includes cross-attention cache preparation and excludes mel feature extraction. The [resident Ultra probe](stages.jsonl) used the first eight verified TED pieces (220.86 s), three pairs per precision on each host. Each synchronized profile reproduced its own normal encoder bytes and token trace. Timing barriers can change scheduling.

| Chip | Whisper encoder s | Whisper decoder s | Helper wall s | Ultra normal FP16 / Q4 s | Feed-forward share FP16 / Q4 |
|---|---:|---:|---:|---:|---:|
| Apple M1 | 3.726 | 4.070 | 8.035 | 2.281 / 2.626 | 54.9% / 53.6% |
| Apple M5 Max | 1.230 | 2.214 | 3.557 | 0.601 / 0.482 | 43.7% / 43.4% |
