# One canonical meeting pipeline

This refactor preserves the existing `fscript` and desktop workflows. Complete
one step, with its tests and documentation, before starting the next.

| Step | Deliverable | Status |
| --- | --- | --- |
| 1a | Shared opt-in accounting of actual model calls and repeated audio input | Locally accepted: four process/differential checks and shared inference regressions passed; CI gate added. |
| 1b | Checked public-audio baseline: quality, speaker attribution, cold startup, warm updates, inference work and finishing time | Next. |
| 2 | Candidate single recognition schedule per source, one bounded revisable tail and explicit commit rules | Planned; compare against the recorded baseline. |
| 3 | Authoritative timeline with separate source/speaker IDs, stable segment IDs and revisions; shared GUI/CLI/export/notes views | Planned. |
| 4 | Affected-region reconciliation, incremental events and periodic checkpoints; default switch and removal of superseded paths | Planned; requires comparative acceptance and complete green CI. |

The existing pipeline recognizes each source for preview, longer-context channel
results and speaker-aligned reading text. It then reconciles the reading view.
This accumulated recognition work was accepted through behavioral tests without
a corresponding quality/cost comparison. The design rule for this refactor is:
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
by a test model from its actual input WAV, including preview, refinement and
speaker-aligned requests. It also checks failed-call accounting, trace I/O failure
with retained audio, and identical saved-audio recognition with tracing on/off.
Run the process tests from the repository root with
`uv run --no-project --with pytest python -m pytest -q tests/test_inference_accounting.py`.
The module entrypoint keeps the repository's `tests` namespace importable.
