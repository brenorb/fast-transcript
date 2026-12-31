---
name: fast-transcript
description: Use fscript for local or remote media transcription, dictation, and live meetings, including selected intervals, streaming results, speaker labels, exports, and notes through installed agents.
---

# Fast Transcript

Use the single `fscript` executable. Everyday transcription needs only a file or
URL: `fscript video.mp4` or `fscript "https://example.com/video"`. It saves the
transcript and prints its absolute path. Diagnostics use stderr; check the exit
status before reading the result. Read the generated file to answer the user.

For quick transcript-first analysis without a saved file, use
`fscript MEDIA --text --stdout`. Text mode keeps timestamps and skips diarization.
Use `--text=plain` for segment lines without timestamps, or `--json --stdout` for
structured text, segments, source information, and timings. Save large results
to a file rather than flooding the agent context.

When only part of the recording matters, transcribe that part directly:

```bash
fscript video.mp4 --last 5:00
fscript video.mp4 --start 10:00 --end 15:00
```

Times accept seconds or clock notation; end is exclusive. Last-duration selection
requires known media duration and conflicts with start/end. Segment timestamps
remain relative to the original recording. Do not transcribe the whole recording
and then discard most of it when a selected interval fulfills the request.

Use `--diarize coreml` when speaker separation is required; missing dependencies
then fail explicitly. Labels distinguish voices, not real names: identify a
speaker from evidence before attributing statements to a person. Text modes skip
diarization even when speaker flags are supplied.

Use `--stream --json` for incremental machine output. Each JSONL event has version,
job_id, sequence, type, and data. Update events replace the provisional snapshot;
completed.data.result is authoritative. Require a completed event and successful
exit before treating the transcript as finished. Cancel with SIGTERM or Ctrl-C;
owned decoder/model helpers stop. An interrupted stream is not a final document.

Remote URLs prefer available manual subtitles when eligible. `--local` forces
local audio recognition; it may require more download/model work. Model downloads
and SDK setup occur on first use. Inspect `fscript models --json` when choosing a
model; `fscript models set NAME` saves the same preference used by the desktop.

For microphone dictation on macOS, `fscript record --duration 10 --json` runs
without terminal interaction. `fscript record --control --json` accepts newline
JSON objects with action start, stop, cancel, or shutdown and reuses one model.
`--hotkey` enables the same warm global hold gesture as the app; ready reports
the actual selected chord and registration availability. Recording events use their own version 1 lifecycle (see `fscript record --help`).
Use stop to finish; closing the controller mid-recording discards the clip.

`fscript permissions --json` inspects automatic-paste access without prompting,
recording, or loading a model. Only an explicit `--request paste` may show macOS's
permission prompt. Do not request access automatically in unattended workflows.
Run through the same app/terminal as delivery; ad-hoc rebuilds can invalidate an
older grant. Missing paste permission does not prevent `export --copy`.

Completed JSON/JSONL can be exported without rerunning recognition:

```bash
fscript export transcript.json --format srt
fscript export transcript.json --format compact --stdout
fscript notes transcript.json
```

Notes use the saved or first installed Codex/Claude/omp agent and its own login
and configured model provider. Use `fscript agents` to inspect availability and
`fscript agents set NAME` to save a preference. Custom agents are configured with
`fscript agents add NAME -- PROGRAM ARGS...`; argv is literal, with no shell.

Use `fscript --help`, nested help such as `fscript notes --help`, or the complete
offline `fscript --manual` when details are needed. Action names are reserved:
for an actual file named notes, models, agents, export, skill, record, meeting,
calls, calendar, or permissions, pass an explicit path such as `./notes` or use
`fscript -- notes`. Help/discovery never loads a speech model or starts a note agent.

For live meetings, `fscript meeting --duration 60 --json` saves microphone and
system audio separately and emits versioned record and reading edits. macOS
14.2+ capture requires OS microphone/system-audio access. `fscript meeting
--control` waits for one JSONL `{"action":"start"}` request; send `stop` to finish
capture and drain recognition. `cancel`/`shutdown` interrupts recognition even
after capture stops. Do not close stdin before stop. Use `meeting status DIR` to
inspect a durable checkpoint and `meeting recover DIR` only after an interrupted
owner exits. Complete results/checkpoints include an authoritative timeline and
its conversation projection for the desktop, exports and notes. Source IDs identify
microphone/system; speaker IDs identify anonymous people. Live update data contains
timeline_changes (upsert/remove by stable record ID) and reading_changes (array
splices for segments/paragraphs), not full text/segments/conversation/timeline.
Apply edits to empty arrays at revision 0 and require matching base_revision.
Paragraph text joined with two newlines is the reading text. Record revisions and
committed word bounds are stable; identity metadata can change without ASR.
The complete protocol is documented in docs/transcript-timeline.md.
Packaged macOS builds infer anonymous, session-local Speaker 1, Speaker 2, etc.
while the meeting runs, using a bundled local streaming model. Read those person
labels from conversation segments/paragraphs, not from Microphone/System source
labels. Uncertain or overlapping speech can remain unlabeled. A speaker_status
event with state unavailable is nonfatal: capture and ordinary ASR continue.
No extra command or enabling flag is needed. The same path labels saved-session
transcription; raw channel evidence remains available for review.
The first live checkpoint is immediate, then transcript.partial.json refreshes at
five-second intervals; checkpoint_revision identifies its saved state. Only
transcript.json is complete for final export/notes. One schedule per source owns
the bounded draft and final tail; there is no separate final recognizer.
completed.result is the full authority and completed.reading_changes supplies the
final tail edits. Plain output prints its final path on stdout and live/revised/final
paragraphs on stderr; --quiet suppresses progress and --json exposes the protocol. The desktop
Record meeting/Stop controls and saved-audio transcription use these same commands.

`fscript calls` inspects current call-app audio metadata without recording or
prompting. `fscript calls --watch --duration 30 --json` streams confirmed call
starts/ends and snapshots for unattended consumers. Calendar times and an open
app alone cannot trigger detection. This inspector does not enable automatic
recording. Detection confirms five seconds of same-app microphone/output activity
and ends after twenty seconds of observed microphone absence. A browser voice
assistant or mic test with playback can qualify; this is an app-level heuristic,
not identification of a meeting or browser tab.

For a stopped or interrupted meeting, run `fscript meeting transcribe SESSION`
to transcribe retained audio without opening capture devices. It repairs an
ownerless recording automatically; --model/--device/--model-dir follow transcribe.
The final path is printed on success; --json emits session events. Ctrl-C cancels
immediately. Failure retains any previous transcript and saved audio. The completed
document's optional meeting manifest reports capture state and track_frames: an
interrupted recording remains interrupted even after all retained audio is
transcribed. Never infer full-meeting capture from recognition completion alone.

Meeting route changes are handled by the shared CLI service. Treat source_status
as live status and result.meeting.route_interruptions as durable coverage evidence.
A stopped session can still contain a reconnect interval with no replacement
audio; recognition completion does not imply uninterrupted recording. Native
microphone/system capture passed on the current built-in devices. USB/Bluetooth
route switching remains unverified.


`fscript calendar` lists the next 24 hours from local macOS EventKit calendars;
`--start RFC3339 --end RFC3339 --json` inventories another complete period.
`calendar status --json` inspects authorization/preference without reading events.
Only explicit `calendar connect` can request full OS access and enable optional
meeting titles. `calendar disconnect` disables future naming without revoking OS
access. `calendar match START END --json` uses the shared full-interval matcher.
Inspection never prompts or loads models; calendar times do not trigger capture.
Named meeting manifests and result.meeting contain optional calendar_event metadata;
existing names survive replay/disconnect. Google calendars must be connected to
macOS Internet Accounts with Calendars enabled; permission alone does not add an
account. Native full access and local inventory passed under the granted GUI's
responsibility; a standalone CLI can have a different authorization context.
Nonempty Google event delivery/matching remains unverified.


`fscript meeting watch` explicitly arms foreground automatic recording; optional
--duration stops watching and finishes the current transcript. --json emits a
versioned outer stream wrapping original meeting events per episode. --control
requires JSONL accept/skip/stop/cancel with episode IDs; suppress/shutdown need no
ID. Do not accept before reserving capture/model resources. A pending offer opens
no capture or model. Manual Stop suppresses the continuing call. Cancel, EOF and
Ctrl-C terminate the whole watch group and retain audio; do not eagerly restart a
failed/cancelled generation into the same ongoing call. `meeting auto` inspects the
passive desktop-startup preference; enable/disable save it without starting a
service. FSCRIPT_MEETING_CONFIG_FILE isolates preferences and watch/capture locks.
Require a completed inner transcript and successful session_exit before consuming
an automatic meeting result. Watch completion or EOF alone is not transcript
success. Use `fscript meeting watch --help` and `fscript --manual` for options.

The desktop automatic-recording toggle saves `meeting auto` preferences and owns
one `meeting watch --control --json`. It reserves the workspace and stops warm
dictation before accepting. Stop suppresses the continuing call; turning off
finishes active capture. Cancel disables the preference; Quit preserves it for
future startup. The GUI and manual CLI share the same meeting decoder/service.
Desktop control acceptance passed with explicit call/audio fixtures and real
local speech recognition. The native automatic CLI lifecycle also passed in an
empty Zoom meeting with camera off and microphone muted, using real native capture
and the cached local model. All final segments agreed with independent batch
recognition in chronological meeting order. Other call apps remain unverified.
Local app audio tests can also qualify: attribution detects call-like activity,
not guaranteed participation in a meeting.

## Desktop library

- Use `fscript library "keyword" --json` for local search. Use `fscript review PATH --json` for one-based passage numbers and a revision. Pass `--expect REVISION` with edits. Keep the returned reviewed document path for subsequent edits and exports.
- Use `fscript play SESSION --at 02:10 --duration 15 --track system --wav` to extract recorded speech. Omit `--wav` for audible playback on macOS. Respect the user's playback preference.
- Preview evidence locally with `fscript ask "question" --json`. Only send excerpts to an authorized agent with `--agent NAME --expect PREVIEW`. Check the answer against the quoted passages.
- Use `fscript batch add FOLDER`, `fscript batch run` and `fscript batch --json` for local media. Check individual failures. Use `fscript vocabulary test "phrase"` to inspect spelling rules.
- Inspect recording size with `fscript library --meetings --json`. Storage backup keeps the original files. Archive removes local audio after verification and requires the user's authorization.
