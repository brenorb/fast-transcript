# Authoritative meeting timeline

The canonical meeting pipeline stores `timeline` in completed
results and partial/final JSON. Live `update` payloads carry `timeline_changes`
and `reading_changes` instead of retransmitting complete transcripts.
This is the default for manual, automatic and saved meetings. Ordinary `fscript`
commands and flags are unchanged.

The schema follows [clig.dev's structured-output guidance](https://clig.dev/#output):
JSON stays on stdout, diagnostics stay on stderr, and automated workflows require
no prompts. The enclosing meeting event remains version 1; the nested timeline
has its own version. Missing `timeline` identifies an older result.

```json
{
  "version": 1,
  "sample_rate": 16000,
  "revision": 2,
  "clean_output": true,
  "source_frames": {"microphone": 32000, "system": 0},
  "records": [{
    "id": "microphone:0",
    "source_id": "microphone",
    "core_start_frame": 0,
    "core_end_frame": 32000,
    "input_start_frame": 0,
    "speaker_id": 1,
    "revision": 2,
    "state": "committed",
    "cues": [{"start_s": 0.2, "end_s": 1.8, "text": "Recognized words."}]
  }]
}
```

`source_id` is the capture source: `microphone` or `system`. `speaker_id` is a
positive session-local person identifier, or null when unknown. A source can
contain several people, and the same person can occur on both sources. Cues carry
words and backend timestamps; source and identity belong to their record.

Frame ranges are half-open and use the declared sample rate. Core ranges do not
overlap within one source. `input_start_frame` can precede the core start because
recognition includes bounded left audio context. Input ends at the core end.
Cue times can therefore overlap the preceding core range; they retain actual
recognition context and are not estimated word-level timestamps. `source_frames`
describes audio observed by the recognition worker; durable capture completeness
and route interruptions remain in the independent meeting manifest.

IDs combine source identity and core start frame. They stay unchanged while a
draft grows, its words change, its identity changes, or it becomes committed.
Repartitioning a draft can replace records with different start anchors. IDs are
scoped to the saved meeting; microphone and system records cannot collide.

Record revisions start at 1. Repeating identical content retains its revision.
Changing words, bounds, identity or state increments it. `committed` seals words,
cue times and audio bounds: it cannot revert to `draft` or replace recognition.
An identity-only correction can revise committed metadata while retaining words.
The snapshot revision advances when a source's records change. Revision counters
are local to a transcription run; a new run starts with a complete snapshot.

Records retain raw recognition evidence. `clean_output` records the existing
repetition-cleanup policy for deterministic reading projections. Raw PCM stays
durable independently of recognition success, revision state and display cleanup.

The shared Rust projection performs source-local context merging, conservative
cross-source echo selection, repetition cleanup and paragraph grouping. Cleanup
follows echo selection so it cannot change which source evidence wins. Export
and headless notes re-project from `timeline` even if cached `text`, `segments`
or `conversation` fields disagree. The stored cleanup policy also applies to
export. Invalid canonical records fail before an external notes agent is started.

The GUI applies incremental edits of this same reading projection in meeting events. Opening a saved
meeting already uses `fscript export ... --format json --stdout`, so it shares
the renderer without implementing recognition or reconciliation in Swift.
Older documents without a timeline keep their existing rendering behavior.

Validation rejects unsupported schema/sample rates, duplicate or mismatched IDs,
zero/invalid revisions, overlapping core ranges, ranges outside observed source
audio, invalid identities and cues outside their actual input bounds. Runtime
updates also reject rewriting committed recognition. Incremental publication and
the default switch remain separate acceptance steps.


## Late speaker identities

A speaker response can revise existing draft or committed identities immediately,
without waiting for the next recognition window. Relabeling reads only timeline
cue times and speaker turns: it has no audio reader or speech-engine dependency.
It preserves record IDs, words, cue times, audio bounds and commitment state, and
increments only changed record revisions and the source revision. Identical
metadata is a no-op. The resulting reading view uses the same shared projection.

Each cue must lie in one known voice region, and all cues in a record must agree.
A coarse cue crossing people or unknown audio stays unattributed; the app does
not guess which words belong to whom. Recognition input context depends on the
voice-region boundaries, independently of the person's display identity. Renaming
a voice cannot change an otherwise identical input range or bypass its cache.

The process regression holds back speaker responses until both sources have
published words, then releases identities with no further audio window available.
It requires higher revisions and unchanged cue vectors and inference trace lines.
Unit checks also cover idempotence, sealed words, ambiguous multi-voice cues and
cached input reuse after an identity rename. Each SDK reply declares a replaced audio interval. Relabeling expands that
interval by the two-second attribution context and half-second recognition
context, then uses binary searches to select committed records. Only that slice
and the bounded draft are relabeled. Multiple replies drained together union
their intervals. The native worker declares its latest 60 seconds; adapters
explicitly replacing their entire timeline still receive complete reconciliation.

One thousand randomized local identity changes compare this bounded selection
with full-history relabeling, including draft and committed records. An eight-hour
fixture verifies that a one-second change in its middle visits at most three
committed records. The worker's retained turn storage and reading projection are
separate concerns; incremental projection/publication follows this change.


## Reading checkpoints

Canonical live updates continue on every changed reading view. The first update
also saves `transcript.partial.json` atomically; later updates refresh that file
at most once every five seconds. `checkpoint_revision` in an update identifies
the timeline revision actually saved there, which can precede the update's
`timeline.revision`. The next changed update after the interval refreshes the
checkpoint. An idle meeting needs no rewrite of identical reading data.

Stop always writes the complete final timeline through the existing pending-file
promotion. Cancellation or a recognition failure can leave a reading checkpoint
behind the live view; raw PCM, its one-second durability checkpoints, route
annotations and recovery remain independent. Re-transcribing retained audio
recovers words beyond the reading checkpoint. There is no new CLI option.


## Incremental record contract

Canonical `update` payloads carry `timeline_changes` version 1 and the companion
reading edits. They omit full `timeline`, `text`, `segments` and `conversation`
fields; complete records remain in checkpoints and terminal results. The outer
event version remains 1. Ordinary commands and flags are unchanged. Older stored
full results remain readable; the current service always transmits edits.

```json
{
  "version": 1,
  "base_revision": 2,
  "revision": 3,
  "clean_output": true,
  "source_frames": {"microphone": 64000, "system": 64000},
  "upsert": [],
  "remove": []
}
```

Start with an empty version-1 timeline, revision 0, the declared cleanup policy
and zero source frames. Require `base_revision` to equal the last applied
revision. Replace records in `upsert` by their stable IDs and remove IDs named in
`remove`; then adopt `revision` and `source_frames`. Sort records by core start
and source order (microphone before system). An upsert has the same record schema
as a full snapshot. Several internal revisions may coalesce into one published
record, so its revision can advance by more than one. Unpublished draft records
that disappear produce no removal. Committed recognition cannot be removed or
rewritten, though its identity can change. Reject unknown removals, duplicate
operation IDs, stale bases, regressing cursors and invalid records atomically.

Each schedule accumulates only changed records and removed published draft IDs;
publication drains and coalesces this buffer. No full-history comparison creates
the changes. The test/benchmark observer applies these transport operations without implementing
recognition or reading policy. Record reconstruction is differentially checked
against complete snapshots in the schedule properties; actual saved results are
compared with independent full export rendering. Schedule checks reconstruct the same authority across
11 publication cadences, including multiple recognition/metadata changes between
publications. Invalid-transition checks require an unchanged consumer snapshot.
Reading projection patches use the companion contract below.


## Reading-view patches

The optional update field `committed_through_s` is the earlier of the two
tracks’ committed core-frame times in seconds. This is a progress hint for
live styling, independent of checkpoint writes. Displayed words can still
change because the next draft includes up to half a second of left context,
and overlap reconciliation, speaker attribution and paragraph layout may change.
Only the completed result is final.

Canonical updates include `reading_changes` version 1, with the same
`base_revision` and `revision` as `timeline_changes`. `segments` and `paragraphs`
each contain one array splice: `start`, `delete` and `insert`. Apply both edits to
the corresponding arrays at the previous revision. Indices count array elements,
so Unicode text needs no byte/UTF-16 offset conversion. Display text is the
resulting paragraph text joined with two newline characters, matching the Rust
reading projection. The first patch applies to empty arrays at revision 0.

The shared native client validates versions, revision order and edit bounds,
constructs both arrays before changing state, and passes the resulting view to
the existing reader. Manual and automatic meetings use the same consumer. Swift
performs no recognition, attribution, overlap matching or paragraph grouping.
Older noncanonical full updates keep their existing display behavior.

Full reading snapshots are omitted from canonical updates. The native consumer
also accepts the earlier experimental shadow form and requires exact agreement
when that reference is present. Its real-process check
runs the GUI's Start/Stop control handshake with WAV transports, then feeds actual
Rust events through direct and watcher-wrapped native decoders, both with and
without full snapshots. Byte fragmentation includes Unicode boundaries. Rust and
Swift each check 2,000 array edits, and malformed native edits must leave the view
and revision unchanged. The live renderer now caches time-connected evidence components. A changed record
invalidates its previous components; new or expanded cues join only components
they overlap. Source-context merging and conservative echo selection reuse the
same Rust policy as full rendering. Disconnected components keep their previous
reading segments. Out-of-order backend cues and context-only cues retain their
source-order dependencies instead of being silently reordered.

Paragraph grouping carries the last open paragraph between segments. It resumes
at the changed splice and stops when its cached carry/emitted output matches the
old state. Materializing the complete view and locating unchanged array prefixes
and suffixes still require linear copying/comparison; reconciliation and word
processing are restricted to invalidated components and paragraph propagation.
A component can span many records if overlapping cues connect them: there is no
arbitrary time cutoff that changes duplicate-selection behavior.

Three thousand randomized changes compare this renderer with full projection,
including echo candidates, cleanup, removals, label changes, long paragraphs and
out-of-order cues. An eight-hour fixture revisits one cue's evidence for a local
identity change, while paragraph grouping propagates to its next stable boundary.
The schedule's 11 publication-cadence comparisons also require identical reading
views. Acceptance with the shadow form required every actual live update to match
full rendering, including real-model paused and echo replay. The accepted live
path now drains record changes directly into this renderer. Checkpoints and Stop
materialize its cached projection and validate the complete record snapshot;
they do not rerun historical reconciliation. Stop applies the final tail changes
before saving. Export independently renders the saved canonical records and is
required to match the cached final view, channel evidence and text.

The benchmark observer retains one current reading view for latency/identity
observations, plus timing metadata and the terminal result. It records raw JSONL
bytes before applying edits, so traffic measurements exclude test enrichment and
continue to count the actual wire. No historical full-view collection is retained.


## Plain CLI progress

The canonical manual and automatic meeting commands render the same reading edits
on stderr without requiring a streaming flag. New paragraphs use `[live]`,
replacements use `[revised]`, and the final tail at Stop uses `[final]`, with the
existing timestamped speaker-line renderer. These are plain lines, including
when redirected or `TERM=dumb`; no cursor escapes are emitted. Revisions can
repeat the corrected paragraph so earlier provisional words are not mistaken for
the final transcript. Stdout remains only the completed document path.

`--quiet` suppresses these status lines while preserving the stdout path. JSON
mode carries structured edits instead of duplicating human transcript lines.
`completed.reading_changes` carries the final tail relative to the last live
revision; `completed.result` remains the complete authoritative result. The same
helper formats manual recording and `meeting watch`; it performs no merging or
recognition. Process tests require text before capture ends, final-tail delivery,
quiet behavior, a clean stdout path and edit reconstruction matching final JSON.


## Verified digital silence

The PCM reader distinguishes exact all-zero input from a decoded model result.
A closed region or full recognition window containing only digital zeros can
advance the committed cursor before speaker confirmation: it contains no words
that later voice boundaries could invalidate. Every nonzero input keeps the
existing confirmation/holdback rule, including model results with no text.
There is no amplitude threshold, VAD guess or additional recognition pass.

This prevents an empty source prefix from occupying the entire eight-second
draft while newer speech waits outside it. The regression reproduces a silent
prefix capped at 16 seconds while source audio has reached 18 seconds; the new
speech must become visible despite a 14-second confirmation limit. A separate
check requires empty ASR output to retain the gate. Raw PCM remains available,
and later identity revisions preserve all committed words and bounds.


## Saved-meeting progress

`meeting transcribe DIRECTORY --json` uses the same record/reading edits while
replaying retained audio. Its readiness declares `requires_start: false`, then
`started` and `restored` identify the saved session. The native client accepts
progress only after a valid restored manifest and model readiness; live-only
capture events remain invalid in saved mode. Manual, automatic and saved meeting
views therefore apply one shared reading-edit consumer.

The real Rust saved-replay differential initially failed with “Invalid live
meeting update.” It now passes with and without shadow fields, including byte
fragmentation. Additional lifecycle checks reject progress before restoration or
model readiness. The desktop process script supplies both live and saved streams;
all 27 client and 29 app checks pass with its WAV/model fixtures and no devices.
