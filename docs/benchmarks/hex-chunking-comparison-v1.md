# Hex-style chunking inside the canonical pipeline

Each cell is **current canonical → Hex-style**. This is an isolated scheduling
comparison inside Fast Transcript, not a comparison of two complete apps.

## Result

The measured Hex-style policy reduces total ASR calls by **46.1%**,
processed input by **23.2%**, and ASR request time by
**37.9%**. Non-overlap word errors total
**55 → 34**; speaker-word errors,
including overlap, total **99 → 80**.
These totals weight the long repeated fixture more heavily; individual cases remain below.

The original adoption checks report **36 passed / 25 failed**.
The complete candidate does not qualify as the real-time default when any gate
fails. No production default was changed by this experiment.

## Quality

| Case | Word errors | Speaker-word errors | WER | cpWER | Labeled coverage | People |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| alternating | 6 → 3 | 6 → 3 | 5.08% → 2.54% | 5.08% → 2.54% | 100.00% → 100.00% | 2 → 2 |
| echo | 4 → 3 | 4 → 3 | 3.39% → 2.54% | 3.39% → 2.54% | 100.00% → 100.00% | 2 → 2 |
| overlap | n/a → n/a | 44 → 46 | n/a → n/a | 37.29% → 38.98% | 83.61% → 83.05% | 2 → 2 |
| pauses | 7 → 4 | 7 → 4 | 5.93% → 3.39% | 5.93% → 3.39% | 100.00% → 100.00% | 2 → 2 |
| long | 34 → 21 | 34 → 21 | 4.80% → 2.97% | 4.80% → 2.97% | 99.73% → 99.72% | 2 → 2 |
| three-voices | 4 → 3 | 4 → 3 | 2.41% → 1.81% | 2.41% → 1.81% | 100.00% → 100.00% | 3 → 3 |

Global WER is undefined for simultaneous voices; cpWER measures words per
speaker after the best label permutation. The third-voice case includes two
different people on the system source. Human references are complete utterances,
not excerpts manufactured around a candidate's cut points.

## End-to-end latency

| Case | Cold first text (s) | First two people (s) | Latest-cue age p95 (s) | Changed-text gap p95 (s) | Stop → complete (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| alternating | 5.522 → 15.636 | 18.114 → 28.834 | 1.949 → 12.046 | 3.052 → 12.130 | 0.400 → 0.960 |
| echo | 5.441 → 14.954 | 18.097 → 26.965 | 1.796 → 6.845 | 2.254 → 12.254 | 0.563 → 2.778 |
| overlap | 5.446 → 15.261 | 19.026 → 25.372 | 2.316 → 8.118 | 2.199 → 9.925 | 0.548 → 0.957 |
| pauses | 5.303 → 15.131 | 22.332 → 28.663 | 2.117 → 12.456 | 4.238 → 14.326 | 0.412 → 1.292 |
| long | 5.713 → 15.220 | 18.124 → 28.257 | 3.255 → 11.930 | 4.042 → 12.897 | 0.420 → 0.515 |
| three-voices | 5.307 → 15.158 | 18.120 → 28.179 | 3.463 → 8.919 | 4.075 → 11.553 | 0.424 → 1.241 |

Latest-cue age is a coarse timestamp proxy, not measured word-emission latency.
Changed-text gaps are reported separately. First text includes fresh-process
startup and model readiness; Stop ends capture and drains the same schedule.

## Actual recognition work and transport

| Case | ASR calls | ASR input (s) | ASR request time (s) | Live events | Live bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| alternating | 53 → 24 | 220.559 → 155.400 | 14.009 → 10.169 | 90 → 21 | 103145 → 32419 |
| echo | 64 → 38 | 277.198 → 217.980 | 16.779 → 12.742 | 85 → 23 | 102425 → 36752 |
| overlap | 57 → 29 | 198.989 → 132.280 | 12.700 → 8.669 | 70 → 19 | 86069 → 29119 |
| pauses | 55 → 29 | 234.462 → 148.000 | 14.793 → 8.853 | 91 → 26 | 103594 → 36191 |
| long | 337 → 181 | 1204.283 → 942.780 | 79.890 → 43.194 | 527 → 152 | 639783 → 226990 |
| three-voices | 65 → 39 | 265.548 → 248.590 | 17.215 → 12.795 | 117 → 36 | 132884 → 52809 |

Every successful recognition request is counted, including growing drafts,
speaker partitions and overlapping input. Timers include adapter IPC/audio
serialization and backend synchronization; they are not GPU-kernel-only time.
Speaker inference is separate and is recorded in the machine-readable report.

## Cold setup and warm requests

| Case | Observed model readiness (s) | Reported ASR load (s) | Warm ASR p50 (s) | Warm ASR p95 (s) |
| --- | ---: | ---: | ---: | ---: |
| alternating | 1.929 → 2.246 | 1.401 → 1.332 | 0.249 → 0.352 | 0.390 → 0.633 |
| echo | 1.872 → 1.978 | 1.340 → 1.446 | 0.247 → 0.323 | 0.414 → 0.595 |
| overlap | 1.804 → 1.883 | 1.274 → 1.341 | 0.231 → 0.254 | 0.401 → 0.559 |
| pauses | 1.932 → 1.824 | 1.330 → 1.297 | 0.266 → 0.253 | 0.412 → 0.558 |
| long | 1.880 → 2.555 | 1.344 → 1.846 | 0.190 → 0.225 | 0.545 → 0.459 |
| three-voices | 1.872 → 1.939 | 1.347 → 1.397 | 0.248 → 0.316 | 0.401 → 0.574 |

Local host: **Apple M5 Max**, arm64, macOS 27.0.1.
ASR: **parakeet-ultra**, local **mps**, runtime photon,
revision `510e6f5a1c4619f39c72b083c091476935734e65`. The same adjacent FluidAudio worker and compiled
LS-EEND DIHARD III 500 ms model serve both arms, locally on CoreML CPU.

One fresh process per arm/case; downloaded model caches exist and OS file cache
is uncontrolled. Warm calls retain the loaded engine. Arms alternate order by
case. The harness runs no parallel local build or model benchmark during pacing.
Fixture/oracle preparation, binary compilation and model downloads occur before
pacing. Runtime initialization and first-call backend work remain included in
the cold observations. This is one
controlled observation per arm/case, not a statistical speedup or general
natural-meeting accuracy claim. Startup cases share the same opening utterance.
No memory requirement is inferred from process state.

## Scope, causality and source provenance

The isolated candidate contains Hex v3.6.1's unmodified chunker and pause detector,
commit `6ee400d3cdae75778a31822faad5924f88a5efc3`, with MIT notice and checked hashes.
It seeks pauses around six seconds, uses a fourteen-second ceiling and two-second
overlap on hard cuts. It consumes completed cuts rather than growing-prefix
previews. It preserves our acoustic partitions, confirmation gate, authoritative
records, projection, incremental transport, capture and cancellation.

VAD, microphone gain, call-app floor hints and model selection are held fixed.
This therefore isolates chunk policy; it does not measure Hex's entire application.
Source WAV hashes match within each pair. Capture clock alignment runs normally
in each arm and can shift/resample retained PCM. Every candidate live cut is
independently replayed on its actual retained PCM; cut bounds must match and
decision availability must be within the 100 ms delivery granularity. There is
no future-audio plan driving recognition. Remainders Hex's 300 ms Stop threshold
would omit are retained and explicitly counted.

The first byte-audit exploratory control was excluded, and its raw artifacts
remain under `target/hex-chunking/paired-v2`. No candidate result from that
incomplete trial enters this table. Final evidence is `target/hex-chunking/paired-v3`.
The control is the canonical stable binary from `fe1d0f4`; candidate source,
adapter, binary and shared-worker hashes are included in the JSON report.

## Failed checks

- alternating: `cold_process_to_first_text_s`
- alternating: `first_two_speakers_s`
- alternating: `warm_latest_text_age_p95_s`
- alternating: `stop_to_completed_s`
- alternating: `asr_input_seconds`
- echo: `cold_process_to_first_text_s`
- echo: `first_two_speakers_s`
- echo: `warm_latest_text_age_p95_s`
- echo: `stop_to_completed_s`
- overlap: `speaker_word_errors`
- overlap: `cold_process_to_first_text_s`
- overlap: `first_two_speakers_s`
- overlap: `warm_latest_text_age_p95_s`
- pauses: `cold_process_to_first_text_s`
- pauses: `first_two_speakers_s`
- pauses: `warm_latest_text_age_p95_s`
- pauses: `stop_to_completed_s`
- long: `cold_process_to_first_text_s`
- long: `first_two_speakers_s`
- long: `warm_latest_text_age_p95_s`
- long: `asr_input_seconds`
- three-voices: `cold_process_to_first_text_s`
- three-voices: `first_two_speakers_s`
- three-voices: `warm_latest_text_age_p95_s`
- three-voices: `stop_to_completed_s`

## Implementation validation

The isolated candidate passes 269 Rust unit tests (one manual microphone check
ignored), 17 command contracts and 9 CLI I/O tests. The benchmark harness passes
all 19 tests, including randomized causal/batching properties and all nine
upstream pause-detector checks. Twelve actual CLI/model sessions and twelve
isolated speaker probes completed. Each candidate's live cut trace matched
independent replay on both retained PCM sources. No GUI or product default changed.

## What to take for Fast Transcript

Keep the authoritative timeline and single-schedule ownership. Do not adopt the
entire 6–14-second, completed-chunk-only policy as the real-time default.

The useful next component is pause/breath-valley detection as a **commit-boundary
hint**, while retaining early drafts, bounded wait and explicit word coverage.
That hybrid has not been measured here: do not promise it all of the quality and
work savings above. Test it as a separate narrow experiment against the same
fixtures before changing the app. Two-second hard overlap and aggressive silence
skipping also need their own evidence; they should not arrive bundled with a
boundary change. Native model streaming is a separate backend experiment.

[Reproduction and predeclared gates](../../experiments/hex_chunking/README.md).
[Machine-readable measurements](hex-chunking-comparison-v1.json).
