# One canonical meeting pipeline

This refactor preserves the existing `fscript` and desktop workflows. Complete
one step, with its tests and documentation, before starting the next.

| Step | Deliverable | Status |
| --- | --- | --- |
| 1a | Shared opt-in accounting of actual model calls and repeated audio input | Complete: process/differential and shared inference checks passed; [all CI gates green](https://github.com/brenorb/fast-transcript/actions/runs/47166786022). |
| 1b | Checked public-audio baseline: quality, speaker attribution, cold startup, warm updates, inference work and finishing time | Complete: all five public cases and separate speaker work measured; see the [baseline table](benchmarks/canonical-meetings-baseline.md). |
| 2 | Candidate single recognition schedule per source, one bounded revisable tail and explicit commit rules | Complete: all five paced comparison gates pass, plus a shared-source third-voice quality gate; [accepted measurements](benchmarks/canonical-meetings-candidate-v3.md). The final release comparison is recorded in step 4d. |
| 3 | Authoritative timeline with separate source/speaker IDs, stable segment IDs and revisions; shared GUI/CLI/export/notes views | Complete locally: typed authority, shared reading projection across live events/saved GUI opens/export/notes, and metadata-only identity revisions; [schema](transcript-timeline.md). Incremental publication remains step 4. |
| 4a | Restrict identity reconciliation to the SDK's affected interval | Complete locally: binary-search selection, 1,000 full-history differential cases and an eight-hour bounded-visit check. |
| 4b | Periodic reading checkpoints, independent of durable raw audio | Complete locally: 12 canonical process checks pass, including skipped intermediate writes, periodic refresh and complete final output. |
| 4c | Affected reading projections and incremental events | Complete locally: affected-component projection, record/reading edits, native manual/automatic consumers and delta-only traffic; property/process/export comparisons pass. Final comparative and GUI acceptance remain in step 4d. |
| 4d | Final release acceptance, default switch and removal of superseded paths | Complete locally: all 51 comparison gates, 76 CLI process checks, 56 native checks, clean bundle verification and real-model packaged acceptance. Stable tagging is gated on complete green CI. |

The replaced control recognized each source for preview, longer-context channel
results and speaker-aligned reading text, then reconciled the reading view. Its
accumulated work had behavioral tests without a corresponding quality/cost
comparison. The design rule for this refactor is:
**Own one canonical transcript and justify recognition work through measured
quality and latency.** Raw audio remains durable independently of inference.

## Inference accounting

Set `FSCRIPT_INFERENCE_TRACE=/absolute/path/trace.jsonl` only for an explicitly
measured run. Every call through the shared `InferenceOutcome::decode_chunk`
boundary appends a version-1 record containing `process_id`, `input_frames`,
`sample_rate`, `elapsed_seconds` and `succeeded`. Repeated and overlapping input
counts again because the model processes it again. Failed engine calls count too.
No samples, transcript words, source paths or model credentials are recorded.

The timer covers `SpeechEngine::transcribe`, including backend IPC and audio
serialization performed by that adapter. Existing GPU synchronization remains
inside the backend. Trace serialization/file I/O is outside that timer and inside
observed end-to-end wall time. This is inference work, not whole-process CPU time
or a memory measurement. It excludes model loading and the separate speaker model.
The baseline will report those scopes separately.

An unset variable performs no trace I/O and keeps the public JSON/CLI contract.
Trace paths use append mode; use a fresh per-run path to avoid combining sessions.
A requested trace that cannot be written fails recognition visibly rather than
silently producing incomplete benchmark data; meeting audio capture retains its
existing independent completion/recovery behavior.

Validation compares every trace request with the frame count independently read
by a test model from its actual input WAV, including overlapping revisable draft requests. The preserved baseline also
counted its preview/refinement/speaker-recognition requests. It also checks failed-call accounting, trace I/O failure
with retained audio, and identical saved-audio recognition with tracing on/off.
Run the process tests from the repository root with
`uv run --no-project --with pytest python -m pytest -q tests/test_inference_accounting.py`.
The module entrypoint keeps the repository's `tests` namespace importable.

## Baseline protocol

`scripts/benchmark_meeting_pipeline.py` drives the actual noninteractive meeting
service with explicitly paced WAV transports. It never opens capture devices.
The input is the complete 15-second Portuguese human-reference benchmark and
the complete 11-second public JFK fixture, with the expected transcript from
transcribe-rs 0.3.8's Parakeet tests. Input and reference hashes are checked.
Utterances are never cut to manufacture speaker changes.

| Case | Construction | Quality reference |
| --- | --- | --- |
| Alternating | A/B/A/B on separate microphone/system sources, one-second gaps | Complete words assigned to their source voice |
| Echo | Same sequence plus system audio delayed 150 ms and scaled to 35% into microphone | Same words once, without counting acoustic duplication as extra speech |
| Overlap | Adjacent complete utterances overlap by two seconds | Per-voice complete words; global inter-speaker word order is undefined |
| Pauses | Four-second gaps between voices | Complete words, with silent intervals preserved |
| Long | Six alternating sequences, 336 seconds total | Same references and identities across returning voices |

The scorer reuses the established benchmark's normalization: lowercase, remove
Unicode punctuation, preserve accents/numerals, collapse whitespace. Global WER
is word edits divided by reference words. It is explicitly null for overlap.
Speaker-concatenated WER (cpWER) concatenates each voice's words and finds the
minimum edit count over speaker-label permutations, padding missing/extra voices
with empty transcripts. A separate unlabeled cluster participates in matching;
labeled-word coverage and the number of actual labels remain visible so a good
single-voice word score cannot masquerade as speaker identification.

| Metric | Measurement boundary |
| --- | --- |
| Cold process to first text | CLI launch to first nonempty reading update; includes imports/model initialization, with existing download caches and uncontrolled OS filesystem cache |
| ASR readiness/load | Observer time of `model_ready` plus the engine's separately reported load timer |
| Warm ASR request latency | Calls after the first, in the same retained loaded engine; no restart between requests |
| Visible update gap | Time between changed, nonempty reading texts; includes deliberate audio buffering |
| Latest text age | Receipt time since `started`, minus an advancing latest cue end; measured after first text and before Stop; a coarse-cue proxy rather than word-emission latency |
| Finish time | Explicit Stop request write to completed-result receipt |
| ASR work | Count, input frames and elapsed timer for every engine request, including repeated/overlapping regions and adapter IPC; no inference phase is inferred from the final chunk list |
| Protocol traffic | Exact live update count and bytes received on stdout |

The observer streams raw events to disk and retains only timing/type/size records
and the final result. CI guards against retaining every historical full snapshot.
It reads raw pipe chunks with explicit JSONL framing, so buffered-reader read-ahead
cannot delay measurements waiting on an already-consumed file descriptor.
An exploratory run retaining full snapshots is marked incomplete and excluded
from the canonical baseline.

All five cases run sequentially on the same local host/model/device. The default
is one fresh-process observation per case, not a statistical speedup claim;
`--repetitions` records further full observations. Raw audio, references, events,
request traces and per-case metrics stay under the selected output directory.
No process footprint is presented as model RAM usage. Public synthetic cases
establish controlled regression evidence, not general meeting accuracy; additional
held-out multi-voice coverage is required before the default pipeline switch.

Speaker-model work is measured separately after all live ASR cases finish, using
the exact retained PCM mixture and the existing private-worker transport runner.
Each speaker worker initializes once, then processes contiguous one-second
requests while its model stays loaded. Its readiness, first/warm request latency,
request count, input duration, total request wall time and finalization time are
reported as `isolated_speaker_work`. These are local CoreML CPU measurements;
ASR uses the device recorded in each result. Request JSON encoding and input
preparation are outside the speaker request timer. The two models' timers must
not be added to infer live latency because the production models can overlap.
The speaker model must already be cached; missing compiled assets fail preflight.


Reproduce with an optimized `fscript` and adjacent private speaker worker:

```bash
uv run --no-project python scripts/benchmark_meeting_pipeline.py \
  --binary /path/to/preserved-control/fscript --pipeline legacy \
  --speaker-model-dir /path/to/cached/speaker-models \
  --output-dir target/canonical-meetings/baseline
```

The baseline stage is complete locally: four accounting process/differential
checks, twelve benchmark reference/property/process checks, 250 independent
exhaustive speaker-assignment comparisons, and the real local-model cases.
The current installed app is unchanged. Additional decoding schedules require
quality/cost evidence; candidate work starts from this recorded baseline.

The capture recovery E2E gate waits for the system source's `receiving` event
before issuing Stop. It still requires a three-second idle route, the original
0.8-second retry budget and durable resumed audio after the route change. A
fixed 4.8-second Stop previously raced packet delivery on a busy CI runner;
elapsed process time alone does not establish that coverage resumed. The wait
remains bounded to ten seconds and a missing recovery event fails the test.

## Default schedule

The GUI and noninteractive CLI always use the same canonical schedule. No flag
or environment entry is needed. The former internal comparison value `canonical`
remains accepted; `legacy` fails with an instruction to use a preserved baseline
binary. The preview, long final refiner and speaker-driven ASR paths are removed.

The candidate reads the same durable per-source PCM and uses the same loaded
speech engine, control protocol, cancellation, publication and recovery boundary.
It schedules one source at a time through `meetings::schedule::Schedule`:

- A draft covers at most eight seconds of audio, with at most half a second of
  left context. The first attempt uses two seconds. Empty openings retry with
  each further second of source audio until words appear, then use two-second
  refreshes. Polling alone cannot create recognition work.
- A closed speaker region or full eight-second window can be committed after
  the two-second holdback. While speaker detection is active, its confirmed
  prediction cursor also gates commitment. Reading saved audio faster than its speaker
  worker must not turn an incomplete speaker response into a permanent boundary.
- Stop drains speaker detection and commits the remaining short tail through the
  same schedule. It does not run a separate thirty-second final recognizer.
- Cache keys contain the actual audio interval, independently of speaker names.
  Draft cache entries are discarded as the cursor advances. Committed results
  own their words; the draft replaces its previous version.
- If confirmed predictions stop advancing for eight elapsed seconds and lie more
  than eight seconds behind source audio, the same schedule continues with
  unknown identities and ignores stale partial
  turns. A slow helper cannot indefinitely hold the reading view at its first
  draft. Cancellation still terminates the owned helper and preserves raw audio.
- Channel evidence and identified reading text are projections of these same
  decoded regions. Speaker metadata decoration performs no further recognition.

## Recorded experiments

The following entries retain their checkpoint context. The current release
comparison and default status are recorded in step 4d and the
[final table](benchmarks/canonical-meetings-candidate-v4.md). Earlier failed
experiments remain visible rather than being overwritten by the accepted result.

The first alternating-case diagnostic used 50 calls / 189.034 seconds of ASR
input, versus the control's 96 calls / 517.303 seconds. It made seven word and
speaker-word errors versus six in the control (118 reference words). This is
promising work reduction; that early observation did not complete the five-case gate,
and first visible text was later. Its cold startup also overlapped a test build;
that timing is excluded from acceptance. The raw diagnostic remains under
`target/canonical-meetings/candidate-v1/`. An unchanged clean repeat used 47 calls,
173.138 seconds of ASR input and the same seven errors, with first text at 4.675
seconds (control: 5.195). No opening-cadence change was justified. The repeat is
under `target/canonical-meetings/candidate-v1-clean/`; these are single-case
observations, not the complete comparative gate.

The candidate process tests check actual per-region audio hashes, one inference
process, complete request accounting, saved replay, plain export, cancellation
after durable capture and speaker-worker failure. Schedule properties check
bounded audio requests/cache, unchanged committed prefixes, label-only input
reuse, polling invariance and identical committed regions for paced/complete audio.

Before the complete candidate suite is measured, its initial comparison gates are:

| Dimension | Gate against the checked control |
| --- | --- |
| Words and attribution | No increase in aggregate reference-word or speaker-word errors; at most one additional error in each short non-overlap case; no increase in long-case or overlap speaker-word errors |
| Identity coverage | Same number of reference voices; no more than one percentage point less labeled-word coverage in any case; overlap remains explicitly uncertain |
| First text and warm freshness | First-text time and the latest-cue-age p95 proxy each within 0.5 seconds of the control in every case; repeat any failed timing without competing builds before diagnosing |
| Completion | Stop-to-completed time within 0.5 seconds of control in every case |
| Recognition work | At least 30% fewer calls and input frames in both alternating and long cases; no increase in any other case; report request wall time separately |
| Lifecycle and consumers | All capture/cancellation/recovery/process/property/differential checks pass, then stable timeline consumers and actual GUI buttons pass before installation |

These fixture gates are necessary, not sufficient for general meeting quality.
The held-out multi-voice gate and complete green CI still precede a default switch.
Single observations establish regression checks, not statistically significant
speedup claims. A failed gate drives a focused change and another comparison;
it must not be hidden by a favorable average or a missing metric.

The [first complete comparison](benchmarks/canonical-meetings-candidate-v2.md)
failed these gates despite processing 62.8–70.1% less ASR input. It is retained
with all timing, attribution and work measurements. A targeted failing test
demonstrated that clipping ASR cues to the new window start erased real left
context and prevented the shared conservative overlap merger from removing
repeated boundary words. Cues now retain their actual input-context bounds; no
word-matching rule was relaxed. The regression and existing schedule properties
pass. Real-model quality still requires a fresh comparison after correction.

The comparison also reproduced first text arriving after six seconds when an
empty four-second decode narrowly missed the first utterance. The same schedule
now retries an empty opening after one further second, switching to its steady
two-second cadence once text exists. Its regression previously observed requests
at 2/4/6 seconds; it now requires 2/3/4/5/7 for speech beginning at five seconds.
This adapts one schedule rather than adding an independent preview recognizer.

Quality-only replay of copied saved audio exposed a separate fallback bug:
reading samples faster than real time created an apparent eight-second audio
backlog while the speaker worker was healthy. Confirmation progress now has an
elapsed-time watchdog; audio backlog alone cannot activate fallback. The
nineteen-second replay regression previously lost the first speaker and emitted
unknown labels. It now requires both identities throughout, alongside the
existing genuinely stalled-worker test. Original benchmark sessions are copied
before diagnostic replay so their retained transcripts and provenance stay intact.

After these corrections, saved-audio quality screening reached word/speaker-word
errors of 5/5 (alternating), 5/5 (echo), n/a/44 (overlap), 9/9 (pauses) and 33/33
(long). The paused case still failed its original gate: extra words repeated
"na internet" across neighboring recognition inputs whose backend cues differ
by a small gap. A one-second context experiment worsened this case to fifteen
errors and was discarded; the half-second bound remains. The control on the exact
same saved PCM still made seven errors, confirming the remaining regression.
No tolerance is increased and no word-merging rule is relaxed.

A focused partition regression exposed a cause: calculating short-gap identity
inside an already-clipped recognition window discarded its neighboring speaker.
For voices ending at 7.5 seconds and starting at 9 seconds, the full timeline
places their midpoint at 8.25; a window starting at 8 incorrectly assigned its
whole prefix to the next voice. Partitioning now includes two seconds of label
context on both sides, within received audio, before clipping to the requested
audio range. This is the same holdback used by the commit gate and does not add
audio to recognition.
One thousand randomized cases compare this bounded calculation against the
existing full-timeline attribution policy. They pass, and the corrected real-model
replay now matches the same-audio control at seven word and speaker-word errors,
with two voices and complete labeled coverage. The candidate remains disabled by
default until the remaining release gates pass.

The [complete corrected comparison](benchmarks/canonical-meetings-candidate-v3.md)
passes every predeclared schedule gate. All five cases have the same reference
word and speaker-word errors as the control, with 40–52% fewer calls and 54–62%
less processed ASR input. First text is 0.12–0.41 seconds later, within the
declared limit; latest-cue freshness and Stop completion improve. The additional
three-voice fixture matches the control at five word and speaker-word errors
out of 166 reference words, with three identities and complete labeled coverage.
Two people share its system source. This completes the schedule proof, not the
default switch: stable identity/revision records, common consumers, incremental
updates, terminal progress and actual GUI validation remain in the next steps.

The explicit `--case three-voices` validation adds a third public voice from two
complete LibriSpeech validation-clean utterances (`2277-149896-0000/0001`). Both
belong to speaker 2277: they are returning speech from one person, not two new
identities. The sequence is PT/JFK/LibriSpeech/PT/LibriSpeech/JFK. JFK and the third
voice share the system source, which prevents capture-channel labels from
passing for speaker identities. Input and human-reference manifest hashes are
checked, and no utterance is cut. This option requires the existing benchmark
dataset cache and performs no implicit audio download. CI tests construction and
scoring with local synthetic entries; real voice quality is a separate local
control/candidate run. The original default five-case suite remains unchanged.

```bash
uv run --no-project --with pytest python -m pytest -q tests/test_canonical_meeting_cli.py
uv run --no-project python scripts/benchmark_meeting_pipeline.py \
  --binary /path/to/optimized/fscript --pipeline canonical \
  --speaker-model-dir /path/to/cached/speaker-models \
  --output-dir target/canonical-meetings/candidate
```


## Timeline acceptance

The delayed-identity process check passes with unchanged words, stable IDs and
identical inference trace lines. The shared timeline suite has 11 passing process
checks; the Rust suite has 256 unit checks, 17 command contracts and 9 CLI I/O
checks (one manual microphone check is ignored). Export and stubbed headless notes
read canonical records even when cached reading fields are stale.

An optimized follow-up uses the same M5 Max/MPS ASR and pinned CoreML CPU speaker
worker as the accepted schedule comparison. The binary SHA-256 is
`9b21f263d62ee9a0a3b8a532945752592d891f373cf72d8c468dad61c283e485`.
Raw evidence and source patch are retained in
`target/canonical-meetings/candidate-metadata-payload/`, `metadata-paced/`,
`metadata-replay-quality/` and `metadata-three-voice-quality/`.

| Follow-up | Observation |
| --- | --- |
| Same saved paused PCM, quality only | 7 word / 7 speaker-word errors; 2 voices, 100% labeled coverage, matching the control |
| Same saved three-voice PCM, quality only | 5 word / 5 speaker-word errors of 166 reference words; 3 voices, 100% labeled coverage, matching the control |
| Paced alternating, cold launch to first text | 5.447 s (control 5.195 s; within the existing 0.5 s gate) |
| Paced alternating, first two identities | 21.198 s (control 19.486 s); second-voice words were absent before this update |
| Paced alternating, final quality | 6 word / 6 speaker-word errors, 100% labeled coverage, matching the control |
| Paced alternating, ASR work | 48 calls / 214.307 input seconds (control 96 / 517.303) |
| Paced alternating, warm latest-cue age p95 | 1.979 s (control 3.198 s); coarse-cue proxy, not word latency |
| Paced alternating, Stop to completion | 0.375 s (control 2.110 s) |

This is one fresh-process paced observation with cached downloads and uncontrolled
OS filesystem cache; no competing builds or model runs. Quality-only replay does
not measure live latency. Metadata revision is demonstrated without recognition;
this run does **not** show earlier first-two-speaker arrival. Later words remain
subject to the single recognition schedule. The installed app and default pipeline
remain unchanged pending step 4's incremental/checkpoint/default-switch acceptance.


The affected-component renderer passes 265 Rust unit checks, the command/I/O
contracts, all 12 canonical process checks and the Rust-to-Swift direct/watcher
check. Every live update in those checks requires exact agreement with full
canonical rendering. Quality-only real-model replay preserves seven word and
speaker-word errors on the same paused PCM and four on the same echo PCM, with
two voices and complete labeled coverage in each case. These match the checked
control. No latency improvement is inferred from replay or the temporary shadow
comparison. The optimized binary SHA-256 is
`74a74d81421c54afcbc373e277941d8863643a950e7a4e8b9e7030a7db78fa47`;
its source patch and raw evidence are retained under
`target/canonical-meetings/candidate-live-cache-payload/` and
`target/canonical-meetings/live-cache-replay-quality/`.


## Release latency check: silent-source cursor

The retained timeline exposed a concrete starvation case: system-source records
still ended at frame-time 16 while received audio reached 20.644 seconds. Their
words were empty, but speaker confirmation prevented committing the old silent
prefix, so newer JFK speech lay outside the eight-second draft. A failing schedule
regression reproduces this with an 18-second source and a 14-second confirmation
limit. The PCM reader now explicitly marks exact digital zeros. Only this proof
allows a closed/full empty interval to advance before confirmation; empty ASR
output is explicitly tested to retain the gate. There is no new recognizer or
amplitude/VAD heuristic.

The optimized trial SHA-256 is
`df66859734a79b231004016661943331ccacc04fc75993190219c797608e87b8`.
Quality-only replay of the same retained PCM preserves all five accepted scores:
6/6 alternating, 4/4 echo, n/a/44 overlap, 7/7 pauses and 34/34 long word/speaker-word
errors. Label counts and coverage are identical. The held-out three-voice replay
also retains 5/5 errors over 166 reference words, with three labels and complete
coverage. Raw results/source provenance remain under
`target/canonical-meetings/candidate-silence-payload/`, `silence-replay-quality/`
and `silence-three-voice-quality/`.

One paced alternating observation on the same M5 Max/MPS ASR and CoreML CPU
speaker worker, cached downloads/uncontrolled OS filesystem cache and no competing
build/model run, gives:

| Metric | Control | Earlier metadata trial | Verified-silence trial |
| --- | ---: | ---: | ---: |
| Cold process to first text (s) | 5.195 | 5.447 | 5.338 |
| First two speaker identities (s) | 19.486 | 21.198 | 18.094 |
| Word / speaker-word errors | 6 / 6 | 6 / 6 | 6 / 6 |
| ASR calls | 96 | 48 | 51 |
| ASR input seconds | 517.303 | 214.307 | 218.766 |
| Latest-cue age p95 (s; proxy) | 3.198 | 1.979 | 2.056 |
| Visible changed-text gap p95 (s) | 2.158 | 3.962 | 3.132 |
| Stop to completion (s) | 2.110 | 0.375 | 0.437 |

This is an observed latency correction, not a statistical speedup claim. The
visible-change gap remains in the table; it is not interchangeable with latest-cue
age or word-emission latency. The trial passes the existing alternating gates;
the final five-case paced comparison still precedes removing the control paths.


The verified-silence change passes 267 Rust unit checks, 17 command contracts,
9 CLI I/O checks and all 14 canonical process checks (one manual microphone check
remains ignored). This completes the narrow cursor fix. The final full paced release comparison remains outstanding.


The saved-meeting GUI check reproduced a separate lifecycle mismatch: real
canonical replay emitted incremental updates that the native decoder restricted
to live mode. Saved progress now requires a restored manifest and model readiness,
then uses the same reading-edit state. The actual Rust live and saved streams
pass native differential/fragmentation checks; all 56 native client/app process
checks pass. This completes saved replay acceptance before the final comparison.


## Final release comparison and default switch

[The final comparison](benchmarks/canonical-meetings-candidate-v4.md) passes all
51 quality/coverage/latency/work checks, including first-two-speaker arrival within
0.5 seconds of control. Errors and coverage match across all five cases; calls
fall 39–51%, input work 57–62%, and live traffic 52–93%. The held-out shared-source
three-voice check also matches. Some changed-text gaps remain longer and are
reported separately from latest-cue freshness.

The default now owns exactly one source schedule. Its previous preview chunker,
long-context final refiner, speaker ASR decoration/cache and append-only preview
transport are removed. The same loaded engine, supervised cancellation boundary,
raw capture/recovery and final publication decision remain. Every successful
ASR request is represented in the final work list; the old optional preview time
field remains zero for older document readers.

Default-path tests update the obsolete 30/2-window expectation to independent
file recognition of each exact canonical input interval, preserving byte-level
capture/recovery checks. The public `fscript skill` instructions and meeting
protocol docs describe edits/checkpoints/final-tail behavior in the same change.
Native workflow and packaging acceptance are recorded below; stable tagging still
requires complete green CI.


## Default build acceptance

The clean default build passes 267 Rust unit checks (one manual microphone check
ignored), 17 command contracts and 9 CLI I/O checks. The meeting/cancellation/
recovery/speaker/watcher/accounting/benchmark suite has 76 passing checks: 74 in
the broad run and the two obsolete 30-second/final-pass contract assertions in a
corrected focused run. All 27 native client and 29 app/controller process checks
pass. The real controller test reads the projected conversation, requires live
words before Stop, verifies the saved result and replays it identically. It no
longer requires a distinct final recognition pass to change words.

A complete developer app was built from clean committed sources plus only this
default-path patch; unrelated local SDK work was excluded. Bundle permissions,
versions and nested/app signatures pass verification. The packaged CLI discovers
its adjacent speaker worker without an override. A paced public A/B/A/B check
preserves both returning identities, emits 18 live updates, matches independent
file inference for all 10 nonzero canonical input intervals, and retains labeled
exports. Its [report](benchmarks/canonical-meetings-packaged-default.json) records
binary hashes and source-patch provenance. The packaged `fscript skill` describes
the current edit protocol.

A fresh Computer Use visual/button check could not start because macOS was locked
and automatic unlock failed. No unlock/security setting was changed. App button,
window and workspace source files are unchanged from the accepted baseline
`c7e9713`; the prior physical button acceptance remains applicable, and the current
real-CLI native controller checks exercise Start, incremental text, Stop and saved
replay. A fresh visual recheck is deferred until the session is unlocked; it is
not represented as a new observed hardware/UI acceptance.

```mermaid
flowchart LR
  Capture[Microphone and system capture] --> PCM[Durable PCM tracks]
  PCM --> Schedule[One recognition schedule per source]
  PCM --> Speaker[Local speaker model]
  Speaker -->|turns and confirmation| Schedule
  Schedule --> Records[Stable records and revisions]
  Speaker -->|identity metadata only| Records
  Records --> Views[Shared Rust projection]
  Views --> Live[GUI and CLI reading edits]
  Records --> Saved[Checkpoint and final JSON]
  Saved --> Views
  Views --> Exports[Exports and headless notes]
```
