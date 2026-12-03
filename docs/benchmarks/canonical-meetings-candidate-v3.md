# Canonical recognition schedule: accepted core comparison

Each cell is **control → candidate**. Measured locally on 2026-12-03, Apple M5 Max,
arm64 macOS 27.0.1, optimized Rust/Swift payloads. Candidate runtime source: `1698cc6`.
Parakeet Ultra ran on local MPS; the pinned FluidAudio LS-EEND DIHARD III worker
ran on local CoreML CPU. No capture devices were opened.

**All five cases pass the predeclared schedule comparison gates.** Reference word
and speaker-word errors match the control in every case. Calls fall by 40–52%,
and processed ASR input falls by 54–62%. First text is 0.12–0.41 seconds later,
within the declared 0.5-second limit; latest-cue freshness and Stop completion
improve in every case. The existing pipeline remains the default until timeline
consumers, incremental updates and remaining release gates are accepted.

| Metric | Alternating | Echo | Overlap | Pauses | Long |
| --- | ---: | ---: | ---: | ---: | ---: |
| Reference audio (s) | 56.000 → 56.000 | 56.000 → 56.000 | 47.000 → 47.000 | 65.000 → 65.000 | 336.000 → 336.000 |
| Word errors | 6 → 6 | 4 → 4 | n/a → n/a | 7 → 7 | 34 → 34 |
| WER | 5.08% → 5.08% | 3.39% → 3.39% | n/a → n/a | 5.93% → 5.93% | 4.80% → 4.80% |
| Speaker word errors | 6 → 6 | 4 → 4 | 44 → 44 | 7 → 7 | 34 → 34 |
| cpWER | 5.08% → 5.08% | 3.39% → 3.39% | 37.29% → 37.29% | 5.93% → 5.93% | 4.80% → 4.80% |
| Labeled word coverage | 100.00% → 100.00% | 100.00% → 100.00% | 83.61% → 83.61% | 100.00% → 100.00% | 99.73% → 99.73% |
| Emitted speaker labels | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |
| Cold launch → first text (s) | 5.195 → 5.606 | 5.194 → 5.318 | 5.188 → 5.455 | 5.183 → 5.325 | 5.191 → 5.499 |
| ASR readiness observed (s) | 1.920 → 2.043 | 2.051 → 1.868 | 1.942 → 1.920 | 1.897 → 1.937 | 1.845 → 1.916 |
| ASR reported load (s) | 1.391 → 1.505 | 1.506 → 1.338 | 1.398 → 1.385 | 1.359 → 1.392 | 1.309 → 1.364 |
| First two speaker labels (s) | 19.486 → 20.794 | 19.835 → 21.310 | 19.284 → 20.075 | 22.808 → 24.296 | 19.652 → 21.429 |
| Warm ASR request p95 (s) | 0.417 → 0.533 | 0.424 → 0.453 | 0.419 → 0.400 | 0.416 → 0.489 | 0.394 → 0.414 |
| Latest cue age p95 (s; proxy) | 3.198 → 1.936 | 3.327 → 1.771 | 3.446 → 2.837 | 3.466 → 2.136 | 3.079 → 2.592 |
| Visible update gap p95 (s) | 2.158 → 4.127 | 2.336 → 3.330 | 2.034 → 2.322 | 4.060 → 4.462 | 2.226 → 4.747 |
| Stop → completion (s) | 2.110 → 0.387 | 2.363 → 0.805 | 2.299 → 0.253 | 1.384 → 0.421 | 2.134 → 0.395 |
| ASR calls | 96 → 46 | 122 → 66 | 98 → 54 | 113 → 55 | 543 → 326 |
| ASR input processed (s) | 517.303 → 205.154 | 624.054 → 289.501 | 457.003 → 189.986 | 613.203 → 234.662 | 3032.903 → 1182.270 |
| ASR request wall time (s) | 22.418 → 14.150 | 26.203 → 17.261 | 20.893 → 12.416 | 25.457 → 15.519 | 109.622 → 70.941 |
| Speaker requests (isolated) | 57 → 57 | 57 → 57 | 48 → 48 | 66 → 66 | 337 → 337 |
| Speaker input (s; isolated) | 56.001 → 56.002 | 56.001 → 56.000 | 47.001 → 47.002 | 65.001 → 65.002 | 336.001 → 336.002 |
| Speaker cold readiness (s) | 0.037 → 0.031 | 0.026 → 0.027 | 0.026 → 0.027 | 0.040 → 0.028 | 0.030 → 0.028 |
| Speaker first request (s) | 0.015 → 0.015 | 0.014 → 0.016 | 0.015 → 0.014 | 0.015 → 0.014 | 0.015 → 0.015 |
| Speaker warm request mean (s) | 0.011 → 0.011 | 0.011 → 0.011 | 0.011 → 0.011 | 0.011 → 0.010 | 0.011 → 0.011 |
| Speaker request wall time (s; isolated) | 0.637 → 0.613 | 0.632 → 0.608 | 0.544 → 0.535 | 0.716 → 0.674 | 3.838 → 3.680 |
| Speaker finalization (s; isolated) | 0.004 → 0.004 | 0.004 → 0.004 | 0.005 → 0.005 | 0.005 → 0.004 | 0.005 → 0.004 |
| Update events | 81 → 54 | 81 → 63 | 68 → 51 | 93 → 73 | 436 → 336 |
| Update traffic (KiB) | 212.3 → 168.8 | 221.2 → 191.6 | 180.9 → 155.2 | 243.6 → 211.7 | 6870.1 → 5231.0 |

One fresh process per case, cached model downloads and uncontrolled OS filesystem
cache; warm calls retain the loaded engine. No builds or other model benchmarks
ran during the paced comparison. Speaker requests were measured separately after
all ASR cases. Their CPU timers cannot be added to ASR timers to infer concurrent
elapsed time. Global WER is undefined for overlap. Latest-cue age is a coarse-cue
proxy, not word-emission latency. These are controlled regression observations,
not a statistical speedup claim or evidence of general natural-meeting accuracy.

## Additional third-voice quality gate

The same PCM was replayed separately through control and candidate. The complete
PT/JFK/LibriSpeech/PT/LibriSpeech/JFK fixture contains 166 reference words from
three voices. JFK and LibriSpeech share the system source; the two LibriSpeech
utterances belong to the same returning person. Both pipelines emitted three
identities with 100% labeled coverage and **5 word / 5 speaker-word errors (3.01%)**.
This is quality-only evidence; no real-time latency is inferred from replay.

## Remaining release gates

First-two-speaker arrival remains later than the control and is retained in the
main table. Metadata-only revision in the authoritative timeline must be validated
without extra recognition. Non-JSON terminal progress, common GUI/CLI/export/notes
consumers, incremental changes, periodic checkpointing and actual GUI buttons
still precede the default switch and removal of the control paths.

[Machine-readable results](canonical-meetings-candidate-v3.json) include fingerprints,
scopes and the additional fixture references. [Protocol and gates](../canonical-meetings.md)
describe acceptance. [The rejected earlier candidate](canonical-meetings-candidate-v2.md)
remains available to explain the reproduced defects and corrections. Raw recordings,
events and inference traces remain under `target/canonical-meetings/candidate-v3/`;
additional voice evidence is under `target/canonical-meetings/three-voice-quality/`.
