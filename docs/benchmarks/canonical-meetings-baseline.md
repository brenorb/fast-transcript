# Canonical meeting refactor: measured baseline

Measured on 2026-12-03: **Apple M5 Max, arm64, macOS 27.0.1**.

The actual optimized meeting CLI ran on paced public WAV transports; no capture
devices were opened. Speech recognition used **Parakeet Ultra on local MPS**,
revision `510e6f5a1c4619f39c72b083c091476935734e65`. Speaker detection used the
pinned FluidAudio LS-EEND DIHARD III worker on **local CoreML CPU**.

One fresh-process observation per case. Model downloads were already cached;
build/preparation time is excluded and the OS filesystem cache was uncontrolled.
Warm measurements retain the loaded engine within each session. These initial
observations are a controlled baseline, not a general accuracy or speedup claim.

| Metric | Alternating | Echo | Overlap | Pauses | Long |
| --- | ---: | ---: | ---: | ---: | ---: |
| Reference audio (s) | 56.000 | 56.000 | 47.000 | 65.000 | 336.000 |
| Reference words | 118 | 118 | 118 | 118 | 708 |
| Word errors | 6 | 4 | n/a | 7 | 34 |
| WER | 5.08% | 3.39% | n/a | 5.93% | 4.80% |
| Speaker-concatenated word errors | 6 | 4 | 44 | 7 | 34 |
| cpWER | 5.08% | 3.39% | 37.29% | 5.93% | 4.80% |
| Labeled word coverage | 100.00% | 100.00% | 83.61% | 100.00% | 99.73% |
| Emitted speaker labels | 2 | 2 | 2 | 2 | 2 |
| Cold launch → first text (s) | 5.195 | 5.194 | 5.188 | 5.183 | 5.191 |
| ASR readiness observed (s) | 1.920 | 2.051 | 1.942 | 1.897 | 1.845 |
| ASR reported load (s) | 1.391 | 1.506 | 1.398 | 1.359 | 1.309 |
| Warm ASR request p95 (s) | 0.417 | 0.424 | 0.419 | 0.416 | 0.394 |
| Latest text age p95 (s; cue proxy) | 3.198 | 3.327 | 3.446 | 3.466 | 3.079 |
| Stop → completion (s) | 2.110 | 2.363 | 2.299 | 1.384 | 2.134 |
| ASR model calls | 96 | 122 | 98 | 113 | 543 |
| ASR input processed (s) | 517.303 | 624.054 | 457.003 | 613.203 | 3032.903 |
| ASR request wall time (s) | 22.418 | 26.203 | 20.893 | 25.457 | 109.622 |
| Speaker audio requests | 57 | 57 | 48 | 66 | 337 |
| Speaker input processed (s) | 56.001 | 56.001 | 47.001 | 65.001 | 336.001 |
| Speaker cold readiness (s) | 0.037 | 0.026 | 0.026 | 0.040 | 0.030 |
| Speaker first request (s) | 0.015 | 0.014 | 0.015 | 0.015 | 0.015 |
| Speaker warm request mean (s) | 0.011 | 0.011 | 0.011 | 0.011 | 0.011 |
| Speaker audio-request wall time (s; isolated) | 0.637 | 0.632 | 0.544 | 0.716 | 3.838 |
| Speaker finalization wall time (s) | 0.004 | 0.004 | 0.005 | 0.005 | 0.005 |
| Live update events | 81 | 81 | 68 | 93 | 436 |
| Live update traffic (KiB) | 212.3 | 221.2 | 180.9 | 243.6 | 6870.1 |

ASR input includes both sources, silence, overlap and every repeated request.
ASR request timers include adapter IPC and synchronization, not tracing I/O or
model loading. Speaker requests were measured **separately after ASR**, using the
exact retained PCM mixture; JSON request encoding/input mixing are excluded from
those timers. Their totals cannot be added to infer concurrent live latency.

Global WER is undefined for overlap, so that cell is `n/a`. cpWER minimizes word
edits over speaker-label permutations; unlabeled speech is an explicit cluster,
with actual labeled coverage reported separately. Latest-text age uses coarse
ASR cue ends and is not a word-level emission-latency measurement.

The input set contains two public voices and synthetic echo/overlap/pauses. It
does not establish general natural-meeting quality. A held-out multi-voice case
is required before switching the default pipeline.

[Machine-readable results](canonical-meetings-baseline.json) include exact model,
binary, input and reference fingerprints. [Protocol and execution instructions](../canonical-meetings.md)
describe the scoring, timing and regression tests. Raw WAVs, references, events
and request traces remain locally under `target/canonical-meetings/baseline-v2/`.
