# fscript actions

## Additional actions

These subcommands are part of the same fscript executable as file/URL transcription.


```text
fscript notes TRANSCRIPT [destination] [options]
fscript export TRANSCRIPT [destination] [--format FORMAT] [options]
fscript agents [--json]
fscript agents set NAME
fscript agents add NAME -- COMMAND [ARGS...]
fscript agents remove NAME
fscript agents reset
fscript models [--json]
fscript models get [--json]
fscript models set NAME
fscript models reset
fscript skill
fscript skill path
fscript record
fscript record --duration 10
fscript record --control --json
fscript record --hotkey
fscript meeting
fscript meeting --duration 60 --json
fscript meeting watch [--duration SECONDS] [--control] [--json]
fscript meeting auto [status|enable|disable] [--json]
fscript meeting --control
fscript meeting status SESSION [--json]
fscript meeting recover SESSION [--json]
fscript stop [--no-wait] [--json]
fscript calendar [--json]
fscript calendar status [--json]
fscript calendar connect [--json]
fscript calendar disconnect [--json]
fscript calendar --start RFC3339 --end RFC3339 [--json]
fscript calendar match START END [--json]
fscript permissions [--json]
fscript permissions --request paste [--json]
```

## Action defaults

Notes use an installed Codex, Claude Code, omp, or saved custom command. The agent
receives transcript data on stdin and returns Markdown. Default selection is the
saved agent, otherwise the first available built-in in codex/claude/omp order.
Agent availability does not verify login. Sign in using the agent's own CLI;
Fast Transcript never starts an interactive login flow.

## Action options

- `--agent NAME`: override the selected note agent; auto uses automatic detection.
- `--model NAME`: override a built-in agent's language model. Custom commands own their model arguments.
- `--input-format auto|text|json|jsonl`: transcript format; defaults to automatic detection.
- `-o, --output PATH`: notes file or directory, instead of the optional destination operand.
- `--stdout`: print notes without saving a file. A destination of - is equivalent.
- `--title` prints a single meeting title of up to 100 characters. The agent receives up to 6,000 transcript characters sampled from the beginning, middle and end. JSON output carries the title in the notes field. This mode never saves a file.
- `--timeout SECONDS`: positive agent execution timeout; defaults to 300 seconds.
- `--json`: print completion metadata including the Markdown notes and optional saved path.
- `-q, --quiet`: suppress status; keep results and errors.
- `-h, --help`: command help and examples. Nested commands support help.
- `-V, --version`: installed control CLI version.
- `--manual`: complete offline control manual.
- `--man-page`: export this manual in roff format.

## Action output

File input saves INPUT.notes.md and prints its absolute path. Piped input defaults
to stdout. A JSON transcript or complete JSONL stream retains source timestamps
and speakers; a provisional or failed stream is rejected. With --json, stdout is
one completion object instead of a path; the default Markdown file is still saved
unless --stdout or piped-input defaults select stdout. Failed generation leaves
an existing destination unchanged and cannot overwrite the source transcript.

## Agent skill

Run fscript skill to print the bundled SKILL.md as Markdown. It needs no model,
login, network, or configuration and does not install anything. For tools that
need a file path, fscript skill path materializes the same bundled content in
the application configuration directory under skills/fast-transcript/SKILL.md.
FSCRIPT_SKILL_DIR overrides that cache directory. With --json, skill returns
version, name, content, and an optional path. This follows Say It's skill/path
convention while keeping bare skill useful with no additional arguments.

## Paste permissions

`fscript permissions` inspects automatic-paste access for the running process.
It never prompts, opens Settings, posts keys, or starts capture/inference.
With --json, it returns version 1 and paste.supported/paste.granted booleans;
inspection succeeds even when access is absent or the platform is unsupported.
Only the explicit --request paste action asks macOS for event-posting access and
may show its permission prompt. The response reports the effective grant after
the request; requesting access does not imply success. Unsupported requests fail.
No permission is reset, disabled, or automatically granted. Grants depend on the
responsible app/terminal and code identity, so inspect/request from the same
execution path that will deliver text. An enabled Settings entry for an older
ad-hoc build may not authorize the current build. Export --paste stays
noninteractive and fails clearly if access is absent; --copy remains available.

## Microphone dictation

Run fscript record to capture the default macOS microphone and print the finished
plain transcript. Ctrl-C finishes capture and transcribes; a second Ctrl-C cancels.
SIGTERM/SIGHUP cancel immediately with status 130. For unattended use, supply
--duration SECONDS, or --control for explicit JSONL start/stop/cancel/shutdown
requests on stdin. Control mode keeps the loaded model across recordings.
--json selects version 1 lifecycle events; control mode always emits those events.
--output-dir DIR saves completed JSON documents in unique child directories.
Microphone audio is temporary and is removed on completion or cancellation.
Model/device overrides reuse the file-transcription configuration. Help never
opens the microphone or loads a model. See docs/recording.md for the protocol,
permissions, platform coverage, and validation.

With --control --warm-on-start, the first recording starts model loading in parallel with capture. Stopping ends capture before waiting for the model. Cancel discards the recording and keeps the helper warm. No recording is sent for inference until stop. The desktop uses this mode.

With --control --defer-model, ready reports a null model and zero load time.
The first stop loads the model for transcription. Later clips reuse it.
This mode cannot be combined with --hotkey.

With --hotkey, record stays warm and captures while the selected global shortcut
is held. Auto chooses the first available exclusive registration: Control-Shift-
Space, Control-Shift-D, then Control-Shift-Period. The ready event reports
shortcut_label and shortcut_available. Supply --hotkey ctrl+shift+d (or the other
listed chords) to choose explicitly. Shortcut mode may be combined with control;
a failed registration then leaves control recording usable and reports
shortcut_error. Without control, registration failure exits nonzero. Ctrl-C
cancels shortcut mode; it does not finalize an ongoing clip.

## Agent settings

Use fscript agents set NAME to save a built-in or custom agent, or agents set auto to clear
the preference. Agents add stores a literal program/argument array; no shell is
used. Custom commands read the prompt on stdin and write only Markdown to stdout.
They run in an isolated temporary working directory, so use absolute argument
paths. Agents remove deletes a custom profile and clears its default if selected.
Agents reset removes only the note-agent settings, leaving ASR models and agent
logins untouched. Put global --json before the custom command's -- separator.

Settings live in agents.json in the same platform configuration directory as the
ASR preference. FSCRIPT_NOTES_CONFIG_FILE overrides that filename. FSCRIPT_AGENT_PATH
replaces executable search paths; otherwise PATH and standard user/Homebrew/nvm
locations are searched. FSCRIPT_CODEX_BINARY, FSCRIPT_CLAUDE_BINARY, and
FSCRIPT_OMP_BINARY override built-in executables.

## Models

Models uses the same catalog as fscript --list-models. Models set accepts
the same names and aliases as fscript --set-default-model and saves to the same
configuration file. Models reset clears only the saved preference and can recover
malformed settings. These commands never download a model or start inference.

Models get prints the effective model: FSCRIPT_MODEL_URL, otherwise the saved
preference, otherwise parakeet-v3-int8. This differs from the compatibility flag
fscript --get-default-model, which reports the saved or built-in choice only.
With --json, each models command returns version 1, saved_default (or null),
environment_override (or null), effective_model, and the shared models array.
Each catalog entry includes name, repository, url, revision, runtime, and advice.
Explicit per-transcription --model still takes precedence over these defaults.

## Transcript export

Export reads a full fscript JSON transcript, a completed event, or a complete
version 1 JSONL stream from a file or stdin. It uses the same Rust renderer as
transcription and never loads a model or decodes media. Plain text input cannot
recover segment timing and is rejected by transcript formats. Incomplete or
failed streams are rejected.

The default format is text (timestamped); --format also accepts plain, compact,
speakers (timestamped), srt, vtt, and json. Repetition cleanup follows the usual
transcription default. File input saves a sibling with the selected extension and
prints its absolute path. Stdin defaults to stdout; --stdout or destination - also
prints the content. A destination file/directory or -o overrides the default.
Existing destinations are replaced atomically after successful rendering; source
transcripts cannot be overwritten. With --json, stdout is version 1 completion
metadata with content and output_path. To obtain a transcript JSON document,
use --format json --stdout; --json itself selects the metadata envelope.
Content is the renderer's string; file/stdout delivery adds a trailing newline.

Export validation compares all seven formats with batch output or saved JSON,
compares document/completed-event/JSONL input, and checks failed writes preserve
existing files. A 500-case Unicode property test checks that serializing and
reloading transcripts preserves all seven renderings.
JSON float parsing preserves round-trip timestamp precision.

Use --format markdown to export existing UTF-8 notes without calling an agent or
parsing transcript JSON. It preserves the notes, including existing final blank
lines, and adds a final newline when absent. Its default destination is
INPUT.export.md. The same atomic writer, source-overwrite guard, stdout, and JSON
metadata options apply. Empty Markdown is rejected.

## Clipboard delivery

Export --copy copies the chosen rendering instead of saving another export file.
The rendered content remains on stdout (or in the --json completion envelope),
and output_path is null. --paste additionally sends Command-V to the positive
--target-pid process ID; specifying that explicit target is required. Both flags
conflict with output paths. Paste preflights macOS event-posting access for the process performing delivery
(CGPreflightPostEventAccess) and waits
up to one second for held modifiers to be released. It reports key delivery,
not an acknowledgement that the receiving application accepted the paste.

Clipboard delivery uses /usr/bin/pbcopy on macOS. FSCRIPT_CLIPBOARD_BINARY may
point to a literal stdin-to-clipboard executable (also on other platforms),
without shell evaluation. Failure returns nonzero and never modifies the source
transcript. The existing transcript remains available if copying/pasting fails.
Clipboard export jobs use the shared cancellation supervisor. The desktop checks
that the original app is still active before requesting automatic paste; CLI
callers supplying target-pid own that focus decision. Default automatic paste is
off. These APIs are also usable noninteractively by agents.

## Errors and cancellation

Success is 0; errors are nonzero. Diagnostics use stderr. Notes jobs share the
streaming CLI's process-group supervisor on macOS/Linux. Ctrl-C, SIGTERM, or SIGHUP
returns 130, stops owned helpers, and removes job scratch files. Timeouts fail
without replacing existing notes. The caller must provide a complete transcript;
literal JSON-like prose can be forced with --input-format text.

## Call inspection

`fscript calls` inspects one snapshot of native call-app audio activity without
recording, models, calendar access or permission prompts. --json supplies raw
active audio-process metadata and same-app microphone/output candidates.
--watch confirms five seconds of same-app input/output activity, emits one start
per call, and ends after twenty seconds of observed microphone absence. Unknown
observations and long observation gaps reset timing. --duration SECONDS requires
--watch and stops inspection without a terminal. --json with --watch emits flushed,
versioned JSONL snapshots, started/ended events and a terminal completed event.
Ctrl-C cancels inspection. This command does not automatically record calls.
Native inspection requires macOS 14.2+. See docs/call-detection.md for coverage.

## Live meeting sessions

`fscript meeting` records the default microphone and system output into separate,
private tracks under a new child of ./meetings and shows channel-attributed live
preview on stderr. On success, stdout prints only the absolute completed transcript
path. --quiet hides preview/status without removing this path. It uses the shared
saved model. The capture service requires macOS 14.2+
and OS microphone/system-audio access. The desktop uses these same commands.
Native capture passed local acceptance on built-in devices; see docs/live-meetings.md for the protocol and hardware coverage limits.

`fscript stop` finishes the active meeting from another terminal, a script or an
agent. It equals one Ctrl-C in the recording terminal, waits for pending
transcription, and prints the completed transcript path. --no-wait returns once
the stop is requested and prints the session directory. It exits with an error
when this profile is not recording a meeting; dictation is not affected.

--duration SECONDS stops capture without a terminal. --output-dir DIR chooses the
parent session directory; each recording creates a new child and never overwrites
an existing session. --model, --model-dir, and --device use the media CLI's shared
selection. --json emits flushed version 1 session events. Ctrl-C finishes ordinary
capture and drains pending recognition; a second interrupt cancels. In --control
mode, Ctrl-C cancels immediately.

--control waits for one newline-terminated JSON start request on stdin. Send stop
to stop capture and finish pending transcription, or cancel/shutdown to exit
without a final transcript. Closing stdin before stop interrupts the session;
closing it after stop permits normal completion. Requests use the same action
names as dictation, but one meeting process handles exactly one session. A start
request during an active session is an error. Each line is limited to 64 KiB.

Audio is written/checkpointed independently of model loading and inference.
Recognition failure reports recognition_error and keeps capture running until
stop/duration; saved confirms that audio is durable, not that recognition finished.
Live snapshots use transcript.partial.json with short context windows. Final
recognition uses 30-second windows with 2-second overlap on the same loaded model,
including windows processed during capture. It may revise earlier preview words.
Only successful final recognition publishes transcript.json and a completed event,
using the existing document
schema so export and notes need no meeting-specific rendering logic. Microphone
and System are source channels, not inferred identities of meeting participants.

meeting status SESSION inspects the last durable manifest without loading a model
or opening devices. meeting recover SESSION retains every complete saved sample
from an interrupted, unowned recording, marks it interrupted, and refuses a live
owner. Recovery does not resume capture or claim a complete transcript.

meeting transcribe SESSION repairs an ownerless recording when necessary and
transcribes its retained audio without opening devices. Use --model, --device,
or --model-dir after transcribe to override the same speech-model preference.
No terminal is needed; Ctrl-C cancels immediately. --json emits session events,
including restored with the saved manifest, then model_ready and completed.
There is no live preview pass. The shared final recognition profile is used;
preview_transcribe_seconds is zero. Default stdout is the absolute final path;
--quiet suppresses status. Capture options cannot be combined with a subcommand.

The session lock covers recording and final publication, or the entire saved
transcription. An owned session refuses another recovery/transcription attempt.
Saved tracks must match their stopped/interrupted manifest. A successful retry
atomically replaces transcript.json; cancellation/failure preserves any previous
transcript and raw audio. Completed meeting documents include optional meeting
metadata containing the capture manifest, whose state and track_frames distinguish
successful capture from retained interrupted audio. A completed transcript of an
interrupted recording does not establish complete capture of the meeting.

Completed meeting documents include optional preview_transcribe_seconds, which is
already included in transcribe_seconds but is not represented by the final chunk
list. Final chunk times plus preview time equal total inference time on both
tracks. Backend-reported model load is counted once. Engine calls include their
runtime
audio-file/IPC work; capture waiting, capture-side normalization/storage, and
external notes are excluded. The completed document replaces preview text rather than extending its prefix.


Meeting capture follows default input/output UID and hardware-format changes.
Known transient failures use bounded reconnect attempts; idle system output alone
is not a stall. source_status events describe ready/reconnecting/receiving sources.
The optional result.meeting.route_interruptions array preserves uncertain coverage
and its resolution. Reconnection resolves only when replacement PCM is retained.
A stopped recording can contain stopped_during_reconnect or no_post_route_audio
intervals; consult the manifest instead of assuming every stopped recording has
complete coverage. Permanent/exhausted capture failures prevent completion and
checkpoint interrupted state when storage remains healthy. Crashes/cancellation
can leave recording for explicit recovery. See docs/live-meetings.md for the retry,
clock, publication, and native-acceptance limits.


## Calendar context

Bare fscript calendar lists the next 24 hours from all locally visible EventKit
calendars. Supply both --start and --end RFC 3339 timestamps with timezones for
another complete period. Status reads only authorization and naming preference.
Inspection never prompts or loads a model. Without full access, listing returns
queried:false; match fails instead of implying no matching event.

Only calendar connect requests macOS full calendar access (OS read/write scope;
Fast Transcript only reads metadata) and enables meeting names. Disconnect disables
future naming without revoking OS access or removing saved titles. Background
naming never requests access. Unsupported inspection succeeds; Connect requires
macOS 14.2 or later. Ctrl-C cancels a pending request.

Calendar match START END selects the largest full-recording overlap among titled,
non-all-day, non-cancelled, non-declined events with another attendee or call link.
It requires at least one-quarter overlap of the shorter interval, then breaks ties
by shorter event, earlier start and stable IDs. Calendar times never start capture.
The optional manifest.calendar_event is persisted before final recognition and
included in saved/restored events and result.meeting. Existing names survive replay
and disconnect. Read failures warn without losing audio or failing recognition.

With --json, calendar returns one version-1 object: supported, authorization,
name_meetings, queried, window, calendars, events, matched_event. Dates are UTC
milliseconds. Listing retains personal/all-day/declined events and inventories the
complete requested period; only match filters eligibility. Only match fills
matched_event. No participant identities, links or event notes are stored.
FSCRIPT_CALENDAR_CONFIG_FILE overrides the private calendar.json preferences.
See docs/calendar.md for fields, matching rules, native permission and coverage.


## Automatic meetings

fscript meeting watch explicitly arms foreground automatic recording. It uses the
shared process-attributed detector, starts the existing meeting service once per
continuous confirmed call episode, and stops only automatically owned capture
after twenty seconds of confirmed absence. Overlapping apps share one recording.
Calendar times never start capture. Default stdout prints completed transcript
paths; preview/status uses stderr. --quiet also reaches the meeting child.

--duration limits watching then finishes active capture and final recognition.
Ctrl-C cancels the entire supervised group and retains saved audio. One watcher
per settings profile and one live meeting through final recognition prevent
parallel automatic/manual capture. A manual recording already covering a call is
left running and consumes that episode. Stop cannot restart the same call.
Failure/cancellation disarms that watch generation; restart explicitly.

--control emits offers without opening capture/model. Send newline-terminated
JSON accept/skip/stop/cancel requests with the offered episode, or suppress/shutdown
without an episode. Only a current unconsumed accept can start a session. A GUI
must reserve its workspace before accepting. Each outer meeting event contains
episode and the unchanged inner meeting event; decode each episode independently.
All outer events have version 1 and contiguous sequence. Watch EOF/completion is
not evidence of an inner transcript's success. See docs/automatic-meetings.md for
the complete protocol, ownership, fixture boundaries and remaining native checks.

meeting auto defaults to status. Enable/disable save the desktop startup preference
without capture, model loading or permission prompts; they do not start a daemon.
Watch is an explicit opt-in independent of that preference. Override the shared
meetings.json preference/lock profile with FSCRIPT_MEETING_CONFIG_FILE. The desktop gear/menu toggle uses this preference and one controlled watcher. It
reserves the workspace before accepting an offer; disabling finishes active capture.
Cancel disables the saved preference, while Quit preserves it for future startup.

## Library and review

Run `fscript library` for desktop imports and meetings, or `fscript library "release date" --json` for the first literal, case-insensitive match per document in speech, speaker labels, titles or notes. Use `--root DIRECTORY` to override FSCRIPT_APP_DATA_DIR, `--meetings` for sessions, and `--latest` for the newest stopped session with speech. Byte counts cover direct files, including both saved PCM tracks. This scans local files on demand. It sends nothing to an agent. Use explicit paths for media literally named library or review.

Run `fscript review transcript.json --json` to list timed passages and suggested splits after five minutes without recognized words. Numbers begin at one. For example:

```sh
fscript review transcript.json --cue 2 --speaker Ana --all
fscript review reviewed.json --cue 3 --text-file correction.txt --paragraph
fscript review reviewed.json --cue 8 --split
fscript export reviewed.json --format srt
```

Review writes a separate reviewed.json beside the input. Further edits update that copy atomically. Pass the revision from the JSON preview with `--expect REVISION` to reject stale edits. The desktop editor always checks this value and prompts before leaving a changed passage. Concurrent review writes to one folder are refused. Split copies preserve internal paragraph breaks and are searchable even after another split. The original audio, timeline and transcript remain unchanged. Use the original explicitly for unedited exports. The library favors reviewed.json even after retranscribing the original. Corrections retain cue timing. Split creates two independent transcript copies in part- folders, preserving source timestamps and leaving the recording intact. It does not duplicate audio. Notes are snapshots. Generate them again after correcting a transcript.

Use `fscript notes transcript.json --template technical` for constraints and tradeoffs. Other choices are meeting (default), lecture, business and interview. Templates apply to explicit notes requests only. Your selected agent receives the transcript.

## Meeting playback

`fscript play SESSION --at 12:34 --duration 20 --track system --speed 1.25` plays a saved excerpt through the macOS audio player. Track choices are both (default), microphone and system. The start defaults to zero and duration defaults to 30 seconds with a 120-second limit per request. Use `--wav` to write 16 kHz mono WAV to a pipe or file at original speed, without starting a player. No model or external agent is needed. The command refuses live recordings. Use ./play for a media file named play.

## Meeting questions

Run `fscript ask "When will Atlas ship?" --json` to preview matching passages from stopped meetings locally. Pass `--root DIRECTORY` for a separate desktop library. The preview ranks distinct matching words, including speakers. It considers the first 600 characters per cue and shows up to three matches per meeting, eight total. It favors the reviewed copy. Empty results and unreadable sessions can mean missing evidence.

Run `fscript ask "When will Atlas ship?" --agent codex --expect PREVIEW` with the returned preview ID to send the question and those excerpts to that agent. Omit --expect to send current matches directly. The prompt includes IDs, speakers, times and text. Paths and titles are local metadata. Use only a trusted agent. Its own permissions, logs and online processing apply. The default timeout is 120 seconds. Adjust it with --timeout SECONDS. No answer is written to the meeting. Each claim must cite a known excerpt with a verbatim quote. Check the interpretation by opening that source. Use ./ask for media named ask.

## Desktop preferences

On macOS, `fscript desktop --json` reads the app's saved settings. Run `fscript desktop --paste on` or `--paste off` for shortcut dictation. This does not grant Accessibility permission. Use `fscript desktop --naming-agent codex` to authorize automatic transmission of future meeting excerpts to that agent for titles, or `--naming-agent off` to disable it. Changes apply on the next desktop launch. Quit the app first if you need a change to apply to the very next session.

With a quiet-meeting reminder showing, `fscript desktop --snooze SESSION` asks the app to keep recording for five more quiet minutes. The request is tied to the current prompt. It cannot stop or start recording. Use ./desktop for a file named desktop.

## Personal vocabulary

`fscript vocabulary set "git hub" GitHub` saves a local correction. List spellings with `fscript vocabulary`, preview with `fscript vocabulary test "visit git hub"` and undo with `fscript vocabulary remove "git hub"`. Rules live in vocabulary.json next to the default model settings. Override the path with FSCRIPT_VOCABULARY_FILE. Use ./vocabulary to open a media file named vocabulary.

New local recognition sessions apply these rules to files, dictation and meetings. They match whole words without regard to case and keep literal spacing and punctuation. The longest match wins, and substitutions never cascade. Each recognition result and timed segment is processed separately. A phrase spanning segments can therefore appear differently in plain and timed output. The change is applied before saving new recognition text, so keep original audio if you want to transcribe again without a rule. Existing files, downloaded captions, and reviewed copies stay unchanged. Restart warm CLI sessions to reload.

## Local file queue

Use `fscript batch add folder lecture.wav` and then `fscript batch run`. A run processes complete files one at a time using the selected speech model. Reuse avoids model loading between successful jobs. Directory selection scans common audio and video extensions recursively, skipping hidden entries and symlinks. Pass unusual media paths directly. URLs, clip ranges and speaker detection are outside this queue.

Use `fscript batch --json` to see IDs, source paths, per-file errors and saved state. While running, `fscript batch pause` stops after the current file. Resume with run. Use `fscript batch first ID` to prioritize a waiting item, `fscript batch retry ID` to clear a failure before running again, or `fscript batch remove ID` to forget a row. Removing a row leaves both the input and saved transcript intact. A successful queue command can include failed jobs. Check each item's error field. An interrupted current file restarts from the beginning on the next run.

The default queue and results live in your desktop library. Override it with `fscript batch --root DIRECTORY add folder` and use that root on subsequent invocations. State lives in .batch.json and each saved transcript in ID/transcript.json. Use ./batch to open media named batch.

## Storage and retention

Use `fscript library --meetings --older-than-days 90 --json` to review audio_bytes and archive locations. Age uses meeting start or the last document change for imports. No retention timer deletes files.

* `fscript storage SESSION --backup DESTINATION` creates a new private subfolder under an existing directory. It copies both PCM tracks, the manifest, transcript, corrections, split documents, title and notes when present. It verifies the copies against the source bytes.
* `fscript storage SESSION --archive DESTINATION` makes the same backup and removes the original PCM tracks only after verification. Use a private external drive to free local space. This requires a readable transcript with speech. The local .audio-archive file records the backup path. An interrupted archive can leave one local track. Restore both from the completed backup.
* `fscript storage SESSION --restore BACKUP` takes the specific backup folder, checks matching meeting metadata and track sizes, and fills missing audio without overwriting existing tracks or later edits. Keep the backup secure. Matching metadata and sizes cannot prove that someone has not altered a backup.

Storage actions require an idle session. Choose an existing folder outside the recording for backups. They are ordinary files without added encryption. Use ./storage for a file named storage.

## Desktop update check

`fscript updates --json` contacts the public GitHub releases API only on request. It checks 30 recent releases for a stable macOS package of this architecture with a matching checksum sidecar. It skips developer artifacts, drafts, prereleases and CLI-only releases. The result includes a release page when a package matches. Asset names alone do not validate a download. No files are installed, no credentials are sent and the request includes no library content. Use ./updates for media named updates.
