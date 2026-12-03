# Authoritative meeting timeline

The experimental canonical meeting pipeline adds `timeline` to live `update`
payloads and completed results. The same snapshot is saved in partial/final JSON.
The existing pipeline remains the default while consumer migration and incremental
publication are completed. Ordinary `fscript` commands and flags are unchanged.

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

The GUI receives this same reading projection in meeting events. Opening a saved
meeting already uses `fscript export ... --format json --stdout`, so it shares
the renderer without implementing recognition or reconciliation in Swift.
Older documents without a timeline keep their existing rendering behavior.

Validation rejects unsupported schema/sample rates, duplicate or mismatched IDs,
zero/invalid revisions, overlapping core ranges, ranges outside observed source
audio, invalid identities and cues outside their actual input bounds. Runtime
updates also reject rewriting committed recognition. Identity-only live revisions
and the incremental change protocol are the next parts of this milestone; the
default switch still requires their acceptance.
