# Initial canonical candidate: rejected comparison

Each cell is **control → candidate**. Measured locally on 2026-12-03, Apple M5 Max,
arm64 macOS 27.0.1, optimized Rust/Swift payloads. Candidate source: `dd9bc8b`.
The candidate used Parakeet Ultra on local MPS and the pinned FluidAudio LS-EEND
DIHARD III speaker model on local CoreML CPU, with confirmed prediction cursors.

**This candidate failed the quality and first-text gates and was not installed.**
The default pipeline remains the control. Reducing recognition work alone does
not justify replacing it. These measurements precede the context-overlap and
opening-cadence corrections.

| Metric | Alternating | Echo | Overlap | Pauses | Long |
| --- | ---: | ---: | ---: | ---: | ---: |
| Reference audio (s) | 56.000 → 56.000 | 56.000 → 56.000 | 47.000 → 47.000 | 65.000 → 65.000 | 336.000 → 336.000 |
| Word errors | 6 → 7 | 4 → 9 | n/a → n/a | 7 → 9 | 34 → 55 |
| WER | 5.08% → 5.93% | 3.39% → 7.63% | n/a → n/a | 5.93% → 7.63% | 4.80% → 7.77% |
| Speaker word errors | 6 → 7 | 4 → 9 | 44 → 49 | 7 → 9 | 34 → 55 |
| cpWER | 5.08% → 5.93% | 3.39% → 7.63% | 37.29% → 41.53% | 5.93% → 7.63% | 4.80% → 7.77% |
| Labeled word coverage | 100.00% → 100.00% | 100.00% → 100.00% | 83.61% → 84.25% | 100.00% → 100.00% | 99.73% → 99.73% |
| Emitted speaker labels | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |
| Cold launch → first text (s) | 5.195 → 5.170 | 5.194 → 6.556 | 5.188 → 6.519 | 5.183 → 6.378 | 5.191 → 6.528 |
| ASR readiness observed (s) | 1.920 → 3.249 | 2.051 → 1.948 | 1.942 → 1.957 | 1.897 → 1.924 | 1.845 → 1.862 |
| ASR reported load (s) | 1.391 → 2.063 | 1.506 → 1.374 | 1.398 → 1.363 | 1.359 → 1.385 | 1.309 → 1.318 |
| First two speaker labels (s) | 19.486 → 21.287 | 19.835 → 21.164 | 19.284 → 19.138 | 22.808 → 23.298 | 19.652 → 21.162 |
| Warm ASR request p95 (s) | 0.417 → 0.425 | 0.424 → 0.459 | 0.419 → 0.377 | 0.416 → 0.441 | 0.394 → 0.513 |
| Latest cue age p95 (s; proxy) | 3.198 → 1.303 | 3.327 → 1.461 | 3.446 → 1.773 | 3.466 → 3.144 | 3.079 → 3.075 |
| Visible update gap p95 (s) | 2.158 → 4.388 | 2.336 → 4.356 | 2.034 → 4.572 | 4.060 → 5.393 | 2.226 → 4.425 |
| Stop → completion (s) | 2.110 → 0.452 | 2.363 → 0.607 | 2.299 → 0.464 | 1.384 → 0.424 | 2.134 → 0.449 |
| ASR calls | 96 → 42 | 122 → 51 | 98 → 51 | 113 → 43 | 543 → 296 |
| ASR input processed (s) | 517.303 → 161.116 | 624.054 → 218.108 | 457.003 → 169.921 | 613.203 → 183.496 | 3032.903 → 1054.048 |
| ASR request wall time (s) | 22.418 → 11.224 | 26.203 → 13.531 | 20.893 → 11.328 | 25.457 → 12.246 | 109.622 → 73.262 |
| Speaker requests (isolated) | 57 → 57 | 57 → 57 | 48 → 48 | 66 → 66 | 337 → 337 |
| Speaker input (s; isolated) | 56.001 → 56.001 | 56.001 → 56.001 | 47.001 → 47.001 | 65.001 → 65.000 | 336.001 → 336.001 |
| Speaker cold readiness (s) | 0.037 → 0.032 | 0.026 → 0.028 | 0.026 → 0.028 | 0.040 → 0.028 | 0.030 → 0.028 |
| Speaker first request (s) | 0.015 → 0.014 | 0.014 → 0.015 | 0.015 → 0.014 | 0.015 → 0.015 | 0.015 → 0.015 |
| Speaker warm request mean (s) | 0.011 → 0.011 | 0.011 → 0.011 | 0.011 → 0.011 | 0.011 → 0.011 | 0.011 → 0.011 |
| Speaker request wall time (s; isolated) | 0.637 → 0.619 | 0.632 → 0.655 | 0.544 → 0.529 | 0.716 → 0.700 | 3.838 → 3.715 |
| Speaker finalization (s; isolated) | 0.004 → 0.004 | 0.004 → 0.004 | 0.005 → 0.004 | 0.005 → 0.004 | 0.005 → 0.004 |
| Update events | 81 → 35 | 81 → 33 | 68 → 24 | 93 → 41 | 436 → 199 |
| Update traffic (KiB) | 212.3 → 110.4 | 221.2 → 117.4 | 180.9 → 75.0 | 243.6 → 128.9 | 6870.1 → 3419.4 |

One fresh process per case, cached model downloads, uncontrolled OS filesystem
cache; warm calls retain the loaded model. No capture devices were opened and
no builds or other model benchmarks ran during this comparison. Speaker work
was measured separately after all ASR cases; its CPU timers cannot be added to
ASR timers to infer concurrent elapsed time. Global WER is undefined for overlap.
Latest-cue age is a coarse-timestamp proxy, not word-emission latency.

ASR input work fell by 62.8–70.1%, but speaker-word errors rose in every case.
The failed context test reproduces one cause: clipping recognized timestamps to
a new window boundary removes the actual left-context overlap needed by the
existing conservative word merger. The failed opening test reproduces another:
empty openings retry at 2/4/6 seconds, missing an opportunity to emit at 5 seconds.
Neither correction adds another recognizer. All five cases must be compared
again after correction. First-two-speaker arrival also remains visibly later;
late identity revision and terminal progress remain release gates.

[Machine-readable results](canonical-meetings-candidate-v2.json) retain payload
fingerprints and measurement scopes. [Control](canonical-meetings-baseline.md)
and [protocol/gates](../canonical-meetings.md) document references and acceptance.
Raw events, audio and traces remain in `target/canonical-meetings/candidate-v2/`.
