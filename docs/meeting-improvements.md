# Meeting usability improvements

Follow-up to the first real meeting trial. Finish each item before starting the
next; preserve shared noninteractive CLI behavior and document changes with code.

| Order | Improvement | Status |
| --- | --- | --- |
| 1 | One reading transcript instead of repeated microphone/system text | Complete; shared CLI/native acceptance passed. |
| 2 | Readable paragraphs, broken by speaker, pause or length | Complete; shared rendering and native acceptance passed. |
| 3 | Follow live text; detach on scrolling up and reattach at the bottom | Complete; native viewport and property checks passed. |
| 4 | One app installation and running instance | Implemented and installed; native/process acceptance passed. |
| 5 | Real-time individual speaker separation | Complete; shared CLI, optimized package, live GUI buttons and canonical installation accepted. Includes Ultra/MPS and normal symlink/wheel entrypoints; see [live speakers](live-speakers.md). |

## One reading transcript

Meeting documents retain their original `text` and source-labeled `segments` as
channel evidence. The optional `conversation` object contains `text` and `segments`
for reading. Live `update` events carry the same object. The desktop, transcript
exports and agent notes use this shared Rust view. JSON retains both views;
source audio and original segment timestamps are not overwritten. Exporting an
older `local-meeting-channels` document derives the view without retranscription
or modifying the source file. Notes apply that same derivation to older inputs.

Workers that advertise `system_only` receive the unattenuated system channel.
Local cues use the source label `Microphone` (reserved timeline ID 4294967295).
This can include multiple people near the device. A fuller microphone copy of
system speech inherits its remote label when unambiguous. Speaker counts refer
to the remote clusters. Older workers retain the mixed input protocol.

The merge compares only microphone and system cues with compatible speaker
labels. It prefers the fuller recognition and breaks ties in favor of system
audio. It preserves single words, same-channel repetitions, nonoverlapping
speech, different known speakers and cues longer than 512 words.

- Four or more words normally require 90% ordered agreement and overlap covering
  half the shorter interval.
- When starts differ by at most 250 ms and ends by at most 400 ms, eight or more
  words allow 85% agreement. Two or three words require an exact match or a
  two-word prefix of a three-word cue.
- When one channel splits a sentence, a confirmed match supports additional
  fragments within the same longer cue. Each needs 90% temporal coverage and
  either a contiguous two- or three-word match or 75% agreement on at least
  eight words.

This filter affects the reading view. Similar simultaneous speech can still
merge, and ambiguous duplicates can remain. Raw audio and channel JSON stay
available for review.

Individual speaker labeling uses the separate shared live-speaker stage described
below; capture-source names are not treated as people.

## Prose paragraphs

`conversation.segments` preserves recognition-cue boundaries. The additional
`conversation.paragraphs` groups them for reading; `conversation.text` separates
paragraphs with blank lines. The same Rust function serves live snapshots, final
documents, older saved documents, the native reader and exports. Swift only lays
out those supplied paragraphs, with a bounded reading width and selectable text.

A paragraph breaks on a speaker change, a pause over 1.8 seconds, a span over
45 seconds, or a word/length limit (100 words, with a 700-character merge limit).
Oversized cues split near sentence punctuation when available. Paragraph timings
bound their source cues; splitting a cue does not invent word-level timestamps.
All original cue text/timing remains available in `segments` and channel evidence.
An unknown speaker stays unknown until actual speaker evidence is available.
Speaker-aware recognition applies the existing pathological-repeat cleanup
before forming reading paragraphs. It uses the same shared cleaner as ordinary
transcription and leaves ordinary repetitions intact.
Each source is recognized only through its own retained duration. A shorter or
empty companion track does not discard speaker labels from surviving audio.

Plain exports and the meeting Copy action preserve paragraph breaks. Timestamped
text and speaker exports use paragraphs; SRT/VTT retain individual cue timing.
Compact output remains explicitly compact. Agent input retains timed cues.
Older conversation objects without paragraphs are rebuilt from their segments.

## Unified transcript validation

The screenshot regression and 1,000 channel-order/Unicode property cases pass.
Process E2E verifies one live reading view before Stop, preserved channel evidence,
independent single-track batch agreement, saved-session replay, legacy exports in
all human formats, and identical deduplicated agent input. The 47 affected meeting,
export and notes checks passed; two process-inspection assertions required a
rerun outside the sandbox because `ps` was denied. All native client/presenter
checks and the isolated Rust regression passed. Tests use explicit audio/model
fixtures; they do not claim acoustic echo cancellation or new native capture coverage.

## Paragraph validation

Five hundred generated long/Unicode inputs preserve every word across paragraph
boundaries and keep the word limit. Explicit checks cover cue joining, pauses,
speaker changes and duration limits. Process E2E compares plain exports with the
JSON paragraph text and verifies that subtitle cues and original channel data
remain intact. All 48 affected process checks, 41 native client/presenter checks,
and the isolated Rust suite (236 library checks plus 26 CLI checks) passed.

## Follow the live transcript

During a live meeting the reader retains the greatest laid-out height at the
current window width. A shorter correction leaves space below the last line,
which subsequent words fill before scrolling resumes. Finishing the meeting
releases that space. The native viewport test exercises shrink, refill and release.

The native reader starts following live file/meeting text at the bottom. Scrolling
up detaches, including when growth arrives during that scroll; subsequent updates
preserve the earlier viewport. Even a one-point upward scroll pauses following.
Scrolling back down to the end or choosing **Jump to live** resumes it.
Layout changes alone do not reattach a paused reader. The bottom check allows
only a quarter point for rounding. Queued follow requests recheck the current
state before moving the viewport.

Saved documents and notes start at the top. Switching document panes resets reader
position. Resizing and final transcript replacement use the same observed geometry;
following does not append or modify transcript data. This is presentation state,
so the CLI event contract remains unchanged and terminal clients own their scroll.

Validation includes 1,000 growth/review/reattach traces, initial saved-document
state, invalid geometry and fractional scrolling. A real NSHostingView/NSScrollView
in an unshown test window verifies initial bottom alignment, growth while reviewing
without a jump, and reattachment followed by further growth. The race test moves
the viewport on the first document growth notification so a deferred SwiftUI
layout still exercises the interval before queued following. The long meeting
test checks both the native input position and the position after editing the
last paragraph. The live stack measures every paragraph so scrolling into
earlier rows cannot revise estimated heights. This trades more layout work on
long meetings for a stable scroll range. These checks need no capture endpoint
or agent.

## One installed app and GUI instance

The canonical local installation is `/Applications/Fast Transcript.app`. The two
previous project/temporary GUIs were confirmed idle, quit normally and unregistered
from Launch Services. Their build bytes, recordings and preferences were retained.
The installed bundle and matching CLI passed deep signature verification. Existing
model/agent/paste choices and Open last meeting remained available.

A per-user OS lease at Application Support/fast-transcript/desktop.lock protects
GUI startup. A lock file remaining on disk is not evidence of a running app. The
file descriptor is close-on-exec and the inode is never removed during release.
Existing older peers are detected before acquiring the lease; simultaneous new
launches are excluded by the OS lock. Scene tasks await the decision before
bootstrapping helpers. Secondary launches reopen the primary document, forward
received media URLs and exit. They never terminate the primary or stop its work.
CLI invocations are independent; meeting capture keeps its existing shared locks.

All 50 native checks passed, including 1,000 peer-order variations, startup waiters,
lock lifetime/inode preservation and an independent Python/fcntl child-process
oracle. Actual GUI launch acceptance then observed a secondary process exit with
workspace=false, the original process reopening its document, and exactly one
installed GUI remaining. The saved meeting opened in the new prose reader; a
screenshot verified its bounded text column and paragraph spacing. No new capture
endpoint, permission grant or external note agent was needed for these checks.

## Live speaker completion and installed entrypoints

On 2026-11-30 the optimized hardened app was exercised using its actual Record
meeting and Stop meeting buttons with isolated preferences and the public
28-second A/B/A/B audio transports. Speaker 1 and Speaker 2 were visible before
Stop in a single prose reader. Stop completed normally, and the saved reading
paragraphs retained Speaker 1 / Speaker 2 / Speaker 1 / Speaker 2. Raw microphone
and system tracks and their source transcripts remained available. No microphone
or system capture device was opened by this fixture check.

The same unmodified release bundle was installed at
`/Applications/Fast Transcript.app`. The older regular `~/.local/bin/fscript`
executable was backed up and replaced with a symlink to that app's bundled CLI.
Both interfaces now use the same 1.2.0 build and adjacent private speaker worker.
The canonical app reopened with the existing Ultra model, Codex agent, paste
preference and last-meeting pointer preserved. Process inspection confirmed one
canonical GUI and no leftover capture or speaker worker. Temporary acceptance
app registration was removed; its fixtures and reports remain separate from
user recordings.

Open **Fast Transcript** from Applications or Spotlight. Click **Record meeting**,
then **Stop meeting**; person labels need no new switch. In a terminal,
`fscript meeting` uses the same behavior and Ctrl-C finishes the recording.
For older sessions, **File → Transcribe saved meeting audio** or
`fscript meeting transcribe SESSION_DIRECTORY` reruns recognition and adds labels.
Simply opening an existing completed transcript does not rerun recognition.

## Inline draft

During recording the first text appears immediately. A change in paragraph
count or the last speaker opens a 400 ms window. The latest reading at the
deadline replaces the previous one, so a quickly retracted break never causes a
scroll. Further updates do not extend the deadline. Completion bypasses the wait.

The macOS reader uses the system secondary label color for provisional words
inside the same selectable paragraph. A shared word prefix across successive
hypotheses with longer audio returns to normal contrast. Changes to speaker
labels or paragraph breaks alone do not confirm words. Committed audio progress
can clear the hint during silence. Corrections always win, and final documents,
clipboard text and export use the engine's text without any presentation markup.

## Meeting workspace

During capture the header keeps the meeting name, capture status, elapsed
time, Stop and settings together. The timer starts on the recording event
and survives window dismissal. Coverage and recognition warnings remain
visible. File, dictation and export controls return when the meeting ends.

When you scroll up during a meeting, **Jump to live** appears in the reader.
It returns to the latest line and resumes following. Scrolling back to the
bottom also resumes following. Saved documents have no live button.

## Choosing a source

At the minimum window width, file and meeting actions occupy their own row.
Expand the selection beside the model and notes agent to edit the range.
Dictation has a separate row. Copy, export and notes appear once a completed
document is available. Recovery remains available for interrupted meetings.

After a meeting finishes or a saved meeting opens, the document stays in
focus. The notes agent is beside Create notes. **Show inputs** reveals the
file, meeting, range and dictation controls without closing the transcript.
Keyboard dictation and file drops remain available while inputs are hidden.
If a partial range is selected, a visible File range button opens its editor
before another file is dropped. Meeting capture ignores file ranges.
