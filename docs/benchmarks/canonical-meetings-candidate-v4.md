# Canonical meeting pipeline: release comparison

Each cell is **control → candidate**. Measured locally on 2026-12-03 on an Apple
M5 Max, arm64 macOS 27.0.1. Optimized candidate runtime: `192be73`; shared native
client acceptance: `491a80b`. Parakeet Ultra revision
`510e6f5a1c4619f39c72b083c091476935734e65` ran on local MPS. The pinned FluidAudio
LS-EEND DIHARD III 500 ms worker ran on local CoreML CPU. No capture devices opened.

**All 51 release checks pass.** Word/speaker-word errors, label counts and coverage
match the control in every case. Calls fall by 39–51%, processed ASR input by
57–62%, and live JSON traffic by 52–93%. First text remains within the declared
0.5-second limit. First-two-speaker arrival, latest-cue freshness and Stop
completion improve in these observations. The table also retains longer
changed-text gaps in some cases; those gaps are distinct from cue freshness.

| Metric | Alternating | Echo | Overlap | Pauses | Long |
| --- | ---: | ---: | ---: | ---: | ---: |
| Reference audio (s) | 56.000 → 56.000 | 56.000 → 56.000 | 47.000 → 47.000 | 65.000 → 65.000 | 336.000 → 336.000 |
| Word errors | 6 → 6 | 4 → 4 | n/a → n/a | 7 → 7 | 34 → 34 |
| WER | 5.08% → 5.08% | 3.39% → 3.39% | n/a → n/a | 5.93% → 5.93% | 4.80% → 4.80% |
| Speaker word errors | 6 → 6 | 4 → 4 | 44 → 44 | 7 → 7 | 34 → 34 |
| cpWER | 5.08% → 5.08% | 3.39% → 3.39% | 37.29% → 37.29% | 5.93% → 5.93% | 4.80% → 4.80% |
| Labeled word coverage | 100.00% → 100.00% | 100.00% → 100.00% | 83.61% → 83.61% | 100.00% → 100.00% | 99.73% → 99.73% |
| Emitted speaker labels | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |
| Cold launch → first text (s) | 5.195 → 5.603 | 5.194 → 5.449 | 5.188 → 5.461 | 5.183 → 5.312 | 5.191 → 5.458 |
| ASR readiness observed (s) | 1.920 → 1.976 | 2.051 → 1.857 | 1.942 → 1.870 | 1.897 → 2.000 | 1.845 → 1.677 |
| ASR reported load (s) | 1.391 → 1.457 | 1.506 → 1.313 | 1.398 → 1.331 | 1.359 → 1.460 | 1.309 → 1.132 |
| First two speaker labels (s) | 19.486 → 18.278 | 19.835 → 18.236 | 19.284 → 19.200 | 22.808 → 22.430 | 19.652 → 18.266 |
| Warm ASR request p95 (s) | 0.417 → 0.451 | 0.424 → 0.386 | 0.419 → 0.396 | 0.416 → 0.394 | 0.394 → 0.362 |
| Latest cue age p95 (s; proxy) | 3.198 → 2.406 | 3.327 → 2.657 | 3.446 → 2.361 | 3.466 → 2.072 | 3.079 → 2.315 |
| Visible update gap p95 (s) | 2.158 → 3.931 | 2.336 → 3.135 | 2.034 → 2.387 | 4.060 → 4.322 | 2.226 → 4.262 |
| Stop → completion (s) | 2.110 → 0.395 | 2.363 → 0.591 | 2.299 → 0.274 | 1.384 → 0.380 | 2.134 → 0.391 |
| ASR calls | 96 → 49 | 122 → 62 | 98 → 55 | 113 → 55 | 543 → 329 |
| ASR input processed (s) | 517.303 → 212.098 | 624.054 → 270.332 | 457.003 → 186.415 | 613.203 → 235.278 | 3032.903 → 1175.940 |
| ASR request wall time (s) | 22.418 → 13.545 | 26.203 → 14.639 | 20.893 → 12.892 | 25.457 → 14.545 | 109.622 → 63.626 |
| Speaker requests (isolated) | 57 → 57 | 57 → 57 | 48 → 48 | 66 → 66 | 337 → 337 |
| Speaker input (s; isolated) | 56.001 → 56.002 | 56.001 → 56.001 | 47.001 → 47.002 | 65.001 → 65.002 | 336.001 → 336.002 |
| Speaker cold readiness (s) | 0.037 → 0.033 | 0.026 → 0.029 | 0.026 → 0.029 | 0.040 → 0.030 | 0.030 → 0.028 |
| Speaker first request (s) | 0.015 → 0.015 | 0.014 → 0.014 | 0.015 → 0.014 | 0.015 → 0.015 | 0.015 → 0.015 |
| Speaker warm request mean (s) | 0.011 → 0.011 | 0.011 → 0.011 | 0.011 → 0.011 | 0.011 → 0.010 | 0.011 → 0.011 |
| Speaker request wall time (s; isolated) | 0.637 → 0.622 | 0.632 → 0.622 | 0.544 → 0.533 | 0.716 → 0.696 | 3.838 → 3.720 |
| Speaker finalization (s; isolated) | 0.004 → 0.004 | 0.004 → 0.004 | 0.005 → 0.004 | 0.005 → 0.004 | 0.005 → 0.004 |
| Update events | 81 → 59 | 81 → 58 | 68 → 76 | 93 → 91 | 436 → 332 |
| Update traffic (KiB) | 212.3 → 77.3 | 221.2 → 79.1 | 180.9 → 87.6 | 243.6 → 101.0 | 6870.1 → 506.6 |

One fresh process per case, existing model download caches and uncontrolled OS
filesystem cache. Warm calls retain the same loaded engine. No competing builds
or model benchmarks ran during pacing. Speaker work was measured separately after
all ASR cases; its CPU timers cannot be added to GPU/adapter timers to infer live
elapsed time. ASR timers include adapter IPC/audio serialization. Global WER is
undefined for overlapping voices. Latest-cue age is a coarse timestamp proxy, not
word-emission latency. These are controlled regression observations, not a
statistical speedup claim or evidence of general natural-meeting accuracy.

## Gates and held-out voices

The original quality/coverage/startup/freshness/completion/work gates remain
unchanged. The release check additionally requires first-two-speaker arrival
within 0.5 seconds of control, after reproducing and correcting a silent-source
cursor stall. Every case passes that check too. Actual work counts every model
request, including repeated/overlapping draft input; it is not inferred from
final reading segments. Traffic counts raw wire bytes before observer enrichment.

The held-out PT/JFK/LibriSpeech/PT/LibriSpeech/JFK fixture preserves **5 word /
5 speaker-word errors over 166 reference words (3.01%)**, three identities and
100% labeled coverage. JFK and LibriSpeech share the system source. This replay
is quality-only; its timing is not a real-time measurement.

## Replacement scope

The measured candidate has one recognition schedule per source, authoritative
record IDs/revisions, metadata-only identities, affected-component projection,
incremental record/reading events and periodic checkpoints. Manual/automatic
plain CLI progress and native live/saved consumers pass process checks. The
old preview/refinement/speaker-ASR control paths are removed only after this
comparison; the default switch retains the measured canonical schedule. Final
default-path process/native/button acceptance is recorded in the milestone ledger.

[Machine-readable report](canonical-meetings-candidate-v4.json) contains every
check, scope, fingerprint and held-out reference. [Protocol and milestone ledger](../canonical-meetings.md)
record prior failed experiments and corrections. Raw source provenance and evidence
remain under `target/canonical-meetings/candidate-silence-payload/`, `candidate-v4/`
and `silence-three-voice-quality/`. The earlier accepted schedule-only comparison
and rejected candidate reports remain intact.
