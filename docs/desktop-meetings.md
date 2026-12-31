# Desktop meetings

The desktop meeting interface uses the same `fscript meeting --control --json`
service as unattended clients. Saved audio uses `fscript meeting transcribe DIR`.
No audio capture, model loading, resampling, transcript merging, recovery policy,
or note-agent adapter is implemented in Swift.

For manual capture, click **Record meeting**, then **Stop meeting**.
New macOS recordings infer anonymous **Speaker 1**, **Speaker 2**, etc. locally
while text arrives. Voice boundaries and text are provisional; overlapping or
uncertain speech can remain unlabeled. No enrollment or extra button is needed.
See [live speaker execution and acceptance](live-speakers.md). Older recordings
can gain labels through **File → Transcribe saved meeting audio**; opening an
existing completed document alone does not run recognition again.
For automatic capture, enable **Record calls automatically** in the gear/menu;
see [automatic meeting controls and acceptance](automatic-meetings.md#desktop-controls-and-acceptance). Microphone and system text appears
in the main document as recognition arrives. Short-context text is provisional;
the final result replaces it. The shared conversation view suppresses simultaneous
cross-channel echoes and presents one transcript in prose paragraphs; the original channels remain in
JSON for review. See [meeting usability](meeting-improvements.md). Audio is saved
independently of recognition. If
recognition fails, the app reports that capture continues until Stop. After
completion, the existing Copy, Export, and Create notes actions call the same CLI
commands as file transcription. External notes remain an explicit action using
the selected agent and its own account.

While a meeting is active, the macOS menu bar contains a monochrome ✍️ logo with its
recording/progress label for accessibility and Stop/Cancel actions. The menu's
status text distinguishes capture, saved-audio replay and finishing. Closing the
main window keeps capture running;
Show transcript reopens it. Removing the indicator cancels the owned job, retaining
saved audio, so it cannot leave an invisible recording. Quit cancels the supervisor
and waits for process cleanup. A microphone/system permission or driver call is
still governed by macOS; the supervisor owns the final termination boundary.
The menu uses Apple's [MenuBarExtra](https://developer.apple.com/documentation/swiftui/menubarextra),
available before the app's macOS 14.2 minimum.

Starting a meeting stops the warm dictation helper before launching the meeting
service. File jobs, dictation, model changes and notes are disabled during capture
and final recognition. Previously prepared shortcut dictation is restored only
after meeting cleanup, and is suppressed on Quit. Late dictation callbacks cannot
replace meeting text or send an old paste. Stopping before the CLI start request
cancels preparation without opening a capture session.

**Open last meeting** reads the existing completed document with `fscript export`
and does not transcribe it again. If no completed result is available, **Transcribe
saved audio** runs the saved-session command. File > Transcribe saved meeting
audio selects another session folder. This can use a newly selected model and
needs no recording permission. The same command repairs ownerless recordings;
interrupted capture remains interrupted after successful recognition.

## Five-minute recording reminder

During live manual and automatic meetings, Fast Transcript asks **Is the meeting
over?** after five minutes without newly recognized speech on either track. The
window floats above other apps even when the transcript window is closed.

- **End and save meeting** takes the same path as **Stop meeting**.
- **Keep recording** schedules another check in five minutes.
- New speech closes the prompt and restarts the timer. Leaving it unanswered
  keeps recording. The reminder itself never stops a recording automatically.

The timer starts at capture readiness and uses advances in recognized speech
timestamps. Silent updates and speaker-label revisions leave it alone. Recognition
delays or failures can cause a reminder during a conversation. The timer is
inactive while replaying saved audio or finishing a transcript.

## Automatic meeting names

In **Settings → Automatic meeting names**, choose an installed agent or leave
the selection **Off** (the default). Sign in through the agent’s own CLI. The
selection is independent of the notes agent. Existing calendar titles take
priority. To generate names even for scheduled meetings, turn off **Use calendar
meeting names** in the meeting settings menu.

For each new completed recording with speech and no title, the selected agent
receives up to 6,000 characters of timed transcript text, including speaker
labels when available. Longer meetings contribute 2,000 characters each from
the beginning, middle and end. The agent may send this text to its provider.
Audio stays local. Opening or reprocessing an old meeting never triggers naming.

The title request runs in the background and asks for a short title in the
main language of the discussion. History, the document header and export
filenames use the result saved in `meeting-title.txt` beside the transcript.
A failed request leaves the transcript and notes intact. Check agent sign-in
and use **Retry naming** in the transcript.

## Reviewing recording interruptions

History marks each affected meeting with its interruption count or **Recording
interrupted**. Open that meeting to see the source, cause, and outcome. Use the
arrows to step through the issues. **Show nearby text** selects the closest
timed paragraph in a completed transcript. **×** hides the banner for this
viewing. Reopening the meeting restores the report.

Live warnings identify the input or output to check while the recorder retries.
The saved report uses the [recording metadata](live-meetings.md) and replaces
these provisional warnings. Times run from the last saved audio on the affected
track to the first new audio or the recording cutoff. When audio overlaps, the
report gives the detection time. An interrupted session also shows the last
saved position on each track. Older reports can lack timing or a cause.

A device change alone cannot tell us whether anyone spoke during the interval.
Check another recording or ask a participant about missing words. Retrying
transcription can help with speech recognition or speaker labels, but it cannot
restore audio that was never recorded.

### Rules for desktop warnings

- Keep a warning with its owning document or operation. Give history rows their
  own metadata. Test switching between a flagged meeting, History, and a clean
  meeting.
- Use `NoticeBanner` for persistent warnings. Require a named dismiss action,
  readable primary text, and a visible next step. Keep the complete diagnostic
  available under **Details** when the summary is shortened.
- Name what failed, where it happened, and what the user can do. Use the
  reported cause when available. Make unknowns explicit and distinguish a
  recoverable processing error from missing input.
- Exercise the control at 720 × 500. Check long messages, duplicate events,
  new issues after dismissal, and multiple sources. See
  [MeetingWarningTests](../desktop/Tests/FastTranscriptAppTests/MeetingWarningTests.swift)
  and [MeetingHistoryTests](../desktop/Tests/FastTranscriptAppTests/MeetingHistoryTests.swift).
- For controls backed by AppKit buttons, use `performClick` and wait for the
  resulting state change. For SwiftUI clicks use [testClick](../desktop/Tests/FastTranscriptAppTests/WindowClick.swift).
  Queue the release before dispatching the press so a synchronous AppKit
  tracking loop can complete even on a runner with no human interaction.

The macOS pre-commit hook checks staged Swift sources. CI runs
`bash scripts/lint_desktop_notices.sh` against the checkout using Xcode’s
SwiftSyntax. It flags direct warning and error labels, empty dismissal callbacks,
missing accessible dismiss controls and small, secondary or single-line banner
text. Automated checks cover common patterns. Reviewers still need to verify
the cause and recommended action against the actual failure.

## Validation

The native decoder checks version/sequence/session identity, capture/model
readiness in either order, saved/restored manifests, cancellation and terminal
publication. Randomized byte fragmentation preserves Unicode and the complete
final replacement. Presenter E2E runs the real CLI with explicit WAV transports
and a deterministic model, verifies updates before Stop, saved replay agreement,
stop before capture, and bounded shutdown during a confirmed blocked inference
request with no surviving model process. Existing native file, dictation,
export/process and window-lifecycle tests remain in the same suite.

### Actual controls and real local inference

Checked on 2026-11-27 on the same Apple M5 Max/macOS 27.0.1 host as the earlier
desktop validation. The isolated ad-hoc-signed development bundle used its own
matching CLI, preferences, model configuration, notes configuration, and output
root under /tmp. The user's installed bundle and defaults were unchanged.
Explicit public-speech WAV transports supplied microphone (16 kHz mono) and
system (48 kHz stereo) input. Neither native audio device was opened and no audio
was played. Recognition used cached parakeet-v3-int8 ONNX locally on CPU.

| Control/workflow | Observed result |
| --- | --- |
| Record meeting | One click started the CLI; Microphone/System rows appeared before Stop. |
| Stop meeting | Closed both tracks at a shared frame and replaced provisional text with the final document; Copy/Export/notes became available. |
| Dictation/resource exclusion | Hold, model/agent changes and file actions were disabled during capture and saved replay. An initial GUI check exposed an enabled native Hold bridge; both the SwiftUI disabled state and guarded presenter entry points now prevent that second recording. |
| Close/reopen | Closing the main window kept the same CLI session running. Opening the bundle from Finder reopened exactly one document in the same app process; live rows continued and Stop completed the same recording. |
| Menu Show transcript/Stop meeting | The user operated both actual menu items in a final fixture run, reopening the closed document and stopping the same session. The saved manifest was stopped, both tracks had 512,671 frames, and the GUI showed Meeting complete. |
| Transcribe saved audio | After cancellation retained raw audio, the button repaired the ownerless session and produced a final transcript. Its manifest remained interrupted and the GUI kept the coverage notice. |
| Open last meeting | Read the completed document through CLI export; showed channel rows and capture coverage without loading a model. |
| Create notes | One click used an explicitly registered local deterministic test agent and saved/displayed Markdown from the recovered transcript. This checks integration, not another real-provider login. |
| Quit | Closed the isolated app; no owned meeting/model helper survived. Automated shutdown also covers a confirmed blocked inference request. |

The first stopped GUI recording retained 1,226,074 frames per channel. Each track
was independently recognized in batch with the same real model and 30-second,
2-second-overlap final settings: all four segments per channel matched exactly.
The close/reopen recording retained 890,561 frames per channel and completed
normally. The recovery check retained 5,279,301 microphone and 5,279,389 system
frames, with interrupted capture preserved in the completed document. These are
correctness checks, not latency, memory, or general speech-accuracy benchmarks.

The window check exposed AppKit status-item windows being counted as documents.
Reopen now selects main-capable document windows, otherwise uses the registered
SwiftUI opener, and returns false after custom handling. A regression test covers
visible status windows. The real reopen log recorded a new document 99 ms after
the callback, with the original process/session preserved. An accessibility
snapshot then timed out; reacquiring the app showed the reopened recording and
allowed Stop. The snapshot timeout is not evidence of a window failure.

The native suite now has 24 passing tests (18 protocol/process client tests and
six presenter/window tests), including Unicode fragmentation, invalid lifecycles,
500 resource-exclusion states, batch/live/saved agreement, preparation stop, and
bounded cancellation after an inference request is confirmed.

### Native audio acceptance

The same frozen committed development bundle then ran without either WAV
transport override. Clicking Record opened native microphone capture and a Core
Audio process tap simultaneously; existing OS grants allowed both without a new
prompt. The defaults were MacBook Pro Microphone (48 kHz, one input channel) and
MacBook Pro Speakers (48 kHz, two output channels). The tap mixes system output
to mono; shared Rust normalization saves each track as 16 kHz mono PCM16.

The checked-in public 15-second Portuguese speech sample was played with afplay
through the normal output during the recording. Both channel labels showed
recognized words before Stop. Stop completed capture and recognition, with no
route interruption in the manifest. Raw tracks were independently wrapped as
WAV and passed through the packaged CLI with the same cached model, CPU device,
30-second chunks and 2-second overlap.

| Track | Retained frames | Duration | Nonzero samples | PCM peak | Final segments | Independent batch agreement |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Microphone | 542,866 | 33.929125 s | 500,738 | 23,378 | 2 | Exact timestamps and text for every segment |
| System | 542,866 | 33.929125 s | 239,578 | 18,154 | 4 | Exact timestamps and text for every segment |

Both sources delivered nonempty audio and ended at the same frame. The microphone
also picked up playback acoustically; this does not demonstrate echo cancellation
or separation of individual remote speakers. This check establishes working
native simultaneous capture, pre-stop local recognition, final publication and
batch agreement on the current built-in devices. The app was then closed and its
owned capture/model processes exited. No real external agent was invoked.

### Menu acceptance and coverage limits

Computer Use could not expose the menu-bar surface safely, so the user operated
the actual menu items. An earlier take stopped through the app window and was
not counted as menu-Stop evidence. In the final take, both Show transcript and
Stop meeting were explicitly confirmed. Filesystem inspection found the same
session stopped with 512,671 frames per track and a completed transcript; a fresh
native UI observation showed Meeting complete. Quit then exited the app. No
microphone was opened in this fixture test.

The Finder reopen path is independently verified. At this earlier acceptance,
real USB/Bluetooth switching, a first-use OS grant flow, echo cancellation and
individual participant diarization remained unverified. The built-in native
capture and scripted route tests did not establish those behaviors. Live speaker inference was
subsequently implemented and accepted with public two-voice transports in the
actual GUI; see [live speaker acceptance](live-speakers.md#installed-gui-acceptance).
That later check does not extend this earlier native-device capture coverage.
