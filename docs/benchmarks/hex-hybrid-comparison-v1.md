# Bounded pause hints: three-way comparison

Each cell is **canonical / Hex-style / hybrid**, in that order. This compares
three scheduling policies inside Fast Transcript, using fresh observations for
all three. It is not a complete-app or model comparison. Production is unchanged.

## Decision and totals

The hybrid does not pass all unchanged adoption checks; keep the current real-time default.

Original acceptance checks: **hex: 37 passed, 24 failed; hybrid: 41 passed, 20 failed**. Startup cross-checks below are separate;
they do not replace the first observation or silently change the primary gates.

| Metric | Canonical | Hex-style | Hybrid |
| --- | ---: | ---: | ---: |
| Word errors (non-overlap) | 55 | 38 | 74 |
| Speaker-word errors (all cases) | 99 | 84 | 117 |
| ASR calls | 629 | 340 | 679 |
| Processed ASR audio (s) | 2403.775 | 1858.060 | 2421.173 |
| ASR request time (s) | 154.718 | 95.853 | 155.552 |

Non-overlap word totals exclude the undefined global ordering during overlap.
Speaker-word totals include all cases. The repeated long fixture has more weight
in totals; use per-case tables too. Request-time observations are not statistical
speedup claims.

## Quality

| Case | Word errors | Speaker-word errors | WER | cpWER | Labeled coverage |
| --- | ---: | ---: | ---: | ---: | ---: |
| alternating | 6 / 3 / 7 | 6 / 3 / 7 | 5.08% / 2.54% / 5.93% | 5.08% / 2.54% / 5.93% | 100.00% / 100.00% / 100.00% |
| echo | 4 / 3 / 18 | 4 / 3 / 18 | 3.39% / 2.54% / 15.25% | 3.39% / 2.54% / 15.25% | 100.00% / 100.00% / 100.00% |
| overlap | n/a / n/a / n/a | 44 / 46 / 43 | n/a / n/a / n/a | 37.29% / 38.98% / 36.44% | 83.61% / 83.05% / 83.47% |
| pauses | 7 / 4 / 8 | 7 / 4 / 8 | 5.93% / 3.39% / 6.78% | 5.93% / 3.39% / 6.78% | 100.00% / 100.00% / 100.00% |
| long | 34 / 25 / 34 | 34 / 25 / 34 | 4.80% / 3.53% / 4.80% | 4.80% / 3.53% / 4.80% | 99.73% / 99.72% / 99.73% |
| three-voices | 4 / 3 / 7 | 4 / 3 / 7 | 2.41% / 1.81% / 4.22% | 2.41% / 1.81% / 4.22% | 100.00% / 100.00% / 100.00% |

cpWER scores words per voice after optimal label permutation. The third-voice
case has two different people sharing system audio. References are complete
Portuguese/JFK utterances plus held-out LibriSpeech utterances, not clips selected
around candidate boundaries. All source/model hashes are checked across arms.

## End-to-end latency

| Case | Cold first text (s) | First two people (s) | Latest-cue age p95 (s) | Changed-text gap p95 (s) | Stop → complete (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| alternating | 12.895 / 15.230 / 5.826 | 22.131 / 28.251 / 18.467 | 8.596 / 11.937 / 1.853 | 3.250 / 12.471 / 2.561 | 0.358 / 0.776 / 0.247 |
| echo | 5.476 / 14.955 / 5.442 | 18.105 / 27.252 / 18.125 | 1.813 / 6.855 / 2.329 | 2.279 / 12.530 / 2.248 | 0.390 / 1.515 / 1.240 |
| overlap | 5.489 / 15.176 / 5.477 | 18.888 / 25.374 / 18.612 | 2.307 / 7.895 / 2.318 | 2.184 / 10.230 / 2.266 | 0.284 / 0.871 / 1.075 |
| pauses | 5.444 / 15.281 / 5.321 | 22.324 / 28.342 / 22.395 | 2.107 / 12.254 / 2.432 | 4.334 / 14.367 / 4.532 | 0.445 / 0.894 / 0.854 |
| long | 5.302 / 15.392 / 5.482 | 18.112 / 27.928 / 18.101 | 2.739 / 11.889 / 2.127 | 4.066 / 12.931 / 3.953 | 0.653 / 0.533 / 0.602 |
| three-voices | 5.455 / 15.709 / 5.462 | 18.107 / 28.600 / 18.118 | 3.253 / 9.718 / 3.457 | 4.045 / 10.780 / 2.364 | 0.481 / 1.758 / 0.457 |

Latest-cue age is a coarse timestamp freshness proxy, not word-emission latency.
Changed-text gaps are separate. Cold first text includes process/model startup;
Stop freezes capture and drains that policy's existing schedule.

## Actual recognition work

| Case | ASR calls | ASR input (s) | ASR request time (s) | Live events | Live bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| alternating | 56 / 25 / 53 | 237.441 / 166.940 / 206.771 | 25.661 / 9.285 / 15.272 | 55 / 22 / 89 | 77810 / 33845 / 104455 |
| echo | 64 / 36 / 73 | 277.198 / 206.510 / 271.886 | 16.697 / 10.630 / 18.333 | 87 / 22 / 90 | 104258 / 35037 / 112961 |
| overlap | 55 / 29 / 61 | 186.414 / 132.280 / 214.541 | 11.606 / 7.986 / 14.432 | 73 / 19 / 71 | 87086 / 29176 / 88483 |
| pauses | 55 / 30 / 61 | 234.628 / 160.540 / 245.173 | 14.244 / 8.302 / 16.824 | 91 / 27 / 93 | 103500 / 37720 / 107379 |
| long | 334 / 183 / 360 | 1202.545 / 962.400 / 1210.120 | 66.972 / 41.604 / 72.296 | 539 / 152 / 545 | 653789 / 229701 / 675024 |
| three-voices | 65 / 37 / 71 | 265.548 / 229.390 / 272.682 | 19.538 / 18.046 / 18.395 | 114 / 33 / 113 | 130833 / 49542 / 132851 |

Every ASR request counts, including drafts, speaker partitions and context.
Timers include adapter IPC and backend synchronization. Separate speaker-model
work is in the JSON; isolated CPU and ASR timers must not be summed into live
elapsed time because production can overlap them.

## Cold setup and retained-engine warm calls

| Case | Readiness observed (s) | Reported ASR load (s) | Warm ASR p50 (s) | Warm ASR p95 (s) |
| --- | ---: | ---: | ---: | ---: |
| alternating | 5.240 / 1.905 / 2.277 | 4.398 / 1.359 / 1.351 | 0.334 / 0.336 / 0.256 | 1.220 / 0.519 / 0.498 |
| echo | 1.834 / 2.065 / 1.595 | 1.296 / 1.531 / 1.060 | 0.252 / 0.266 / 0.238 | 0.396 / 0.507 / 0.414 |
| overlap | 1.943 / 1.900 / 1.681 | 1.399 / 1.362 / 1.134 | 0.218 / 0.227 / 0.231 | 0.391 / 0.482 / 0.402 |
| pauses | 1.880 / 1.918 / 1.892 | 1.331 / 1.360 / 1.326 | 0.254 / 0.210 / 0.260 | 0.393 / 0.523 / 0.428 |
| long | 1.882 / 1.904 / 1.864 | 1.343 / 1.358 / 1.323 | 0.195 / 0.219 / 0.193 | 0.379 / 0.408 / 0.388 |
| three-voices | 1.943 / 2.348 / 1.906 | 1.406 / 1.586 / 1.348 | 0.293 / 0.474 / 0.241 | 0.550 / 0.781 / 0.399 |

The first canonical alternating observation had unusually slow cold startup
(model readiness about 5.2 s; first text about 12.9 s). No competing inference or
build process was found in the process check. The original data is retained.
After the primary suite, the same alternating scenario was repeated for all three
arms to cross-check startup conditions. This repeat is not pooled into totals or
used to replace the original observation:

| Arm | Cold first text (s) | Readiness (s) | Warm request p95 (s) | Word errors |
| --- | ---: | ---: | ---: | ---: |
| control | 5.641 | 2.644 | 0.592 | 6 |
| hex | 15.293 | 2.475 | 0.725 | 3 |
| hybrid | 5.603 | 2.398 | 0.603 | 7 |

Startup/backlog conditions can also change draft request counts. Keep the
cross-check's complete work/latency observations separate too:

| Arm | ASR calls | Input (s) | Request time (s) | Cue age p95 (s) | Stop (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| control | 52 | 220.155 | 20.116 | 2.284 | 0.480 |
| hex | 24 | 155.400 | 11.910 | 12.052 | 1.460 |
| hybrid | 53 | 206.182 | 21.760 | 2.180 | 0.580 |

## Exact hybrid and causality

The hybrid retains canonical's early drafts, two-second cadence (one-second
empty retry), eight-second maximum revisable window and half-second context.
Hex's original pause/valley math supplies causal soft-boundary hints, with its
detector ceiling mechanically reduced from fourteen to eight seconds. Generated
source changes only that constant; inner doc comments are made include-compatible.
Hard-cut endpoints and Stop tails supply no hints. Hints must be at least three
seconds beyond the current core start and inside its existing eight-second bound.

An unconfirmed hint splits the draft while recognition continues over the
remaining available tail. It cannot freeze text at the hinted endpoint. Existing
speaker confirmation, exact-silence proof, stable IDs/revisions, immutable
committed words, shared projection, incremental edits and durable PCM remain.
No second recognizer, VAD change, gain change or call-app UI hint is introduced.

Both detectors receive actual normalized PCM. Independent retained-PCM replay
checks all live hint/cut positions and availability within the 100 ms input-batch
width. Capture clock alignment is unchanged and can resample/shift each run's PCM;
input WAVs match exactly. Tests compare the hybrid without hints to the exact
baseline implementation from its archived commit, rather than another wrapper
around the hybrid. The frozen Hex binary/source is verified against `7add54d`.

## Observed echo interaction

The hybrid's echo reading repeats `what your country can do for you` across
the two remote turns. Its raw microphone/system cue boundaries differ: one
microphone interval starts at about 20.5 s while the system's longer cue still
contains that phrase. The shared reading cleanup is held fixed in all arms.
This is an observed final-reading regression consistent with sensitivity to
independent per-track boundaries; it does not isolate a fault in the acoustic
pause detector. Live detector replay still matches the original boundary math.
No cleanup rule or threshold was changed to improve this candidate's score.

## Scope

Host: **Apple M5 Max**, arm64, macOS 27.0.1. ASR:
**parakeet-ultra**, local **mps**, runtime photon,
revision `510e6f5a1c4619f39c72b083c091476935734e65`. All arms use the identical adjacent FluidAudio
LS-EEND DIHARD III 500 ms worker on local CoreML CPU.

One fresh process per arm/case; downloads cached, OS filesystem cache uncontrolled,
and warm requests retain their loaded engine. Order rotates by case, giving each
arm each position twice. Fixtures/oracles/builds are prepared outside pacing;
runtime initialization/first-call backend work stay in cold observations. The
harness launches no competing model or build during pacing. No capture devices
open. These are fixture-specific controlled observations, not general meeting
accuracy estimates. Opening utterances are shared across startup cases. No memory
requirement is inferred from process state.

## Recommendation scope

Keep the current canonical live default. The measured hybrid retains early
draft requests on growing prefixes; a later acoustic boundary cannot refund
that work. Unlike Hex-style completed chunks, a hint can also create another
tail to recognize. The request accounting above includes both effects; this
candidate does not inherit completed-chunk savings simply by borrowing its
boundary detector.

A detector hint is not automatically a good independent cut on every
echo-correlated source. Coordinating hints across related tracks or obtaining
more reliable word-level overlap evidence would be separate, unmeasured changes;
these results do not establish that either fixes the regression. Keep the same
canonical ownership, early-draft and committed-prefix protections for any follow-up.

## Validation

All 18 primary live trials and three separate startup trials completed, followed
by their isolated speaker-work measurements. Every candidate live cut/hint audit
matched independent retained-PCM replay. After all timed inference finished,
23 benchmark checks passed, including the nine upstream pause tests. The clean
hybrid source passed 271 Rust unit tests, 17 command contracts and nine CLI I/O
checks; one manual microphone test remains ignored. Differential checks compare
the no-hint path to the exact archived canonical implementation. Properties cover
immutable commits, bounded tails/cache, causal hints, repeated polling and
continued draft-tail coverage while confirmation is pending. No GUI code changed.

## Failed primary checks

- hex / alternating: `cold_process_to_first_text_s`
- hex / alternating: `first_two_speakers_s`
- hex / alternating: `warm_latest_text_age_p95_s`
- hex / alternating: `asr_input_seconds`
- hex / echo: `cold_process_to_first_text_s`
- hex / echo: `first_two_speakers_s`
- hex / echo: `warm_latest_text_age_p95_s`
- hex / echo: `stop_to_completed_s`
- hex / overlap: `speaker_word_errors`
- hex / overlap: `cold_process_to_first_text_s`
- hex / overlap: `first_two_speakers_s`
- hex / overlap: `warm_latest_text_age_p95_s`
- hex / overlap: `stop_to_completed_s`
- hex / pauses: `cold_process_to_first_text_s`
- hex / pauses: `first_two_speakers_s`
- hex / pauses: `warm_latest_text_age_p95_s`
- hex / long: `cold_process_to_first_text_s`
- hex / long: `first_two_speakers_s`
- hex / long: `warm_latest_text_age_p95_s`
- hex / long: `asr_input_seconds`
- hex / three-voices: `cold_process_to_first_text_s`
- hex / three-voices: `first_two_speakers_s`
- hex / three-voices: `warm_latest_text_age_p95_s`
- hex / three-voices: `stop_to_completed_s`
- hybrid / alternating: `asr_calls`
- hybrid / alternating: `asr_input_seconds`
- hybrid / echo: `word_errors`
- hybrid / echo: `speaker_word_errors`
- hybrid / echo: `warm_latest_text_age_p95_s`
- hybrid / echo: `stop_to_completed_s`
- hybrid / echo: `asr_calls`
- hybrid / overlap: `stop_to_completed_s`
- hybrid / overlap: `asr_calls`
- hybrid / overlap: `asr_input_seconds`
- hybrid / pauses: `asr_calls`
- hybrid / pauses: `asr_input_seconds`
- hybrid / long: `asr_calls`
- hybrid / long: `asr_input_seconds`
- hybrid / three-voices: `word_errors`
- hybrid / three-voices: `speaker_word_errors`
- hybrid / three-voices: `asr_calls`
- hybrid / three-voices: `asr_input_seconds`
- hybrid / aggregate: `aggregate_word_errors`
- hybrid / aggregate: `aggregate_speaker_word_errors`

[Protocol, implementation and reproduction](../../experiments/hex_chunking/HYBRID.md).
[Machine-readable report](hex-hybrid-comparison-v1.json).
