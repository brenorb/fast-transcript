# Desktop application

Fast Transcript has a native macOS interface around the same Rust CLI, with
file/URL transcription, dictation, live meetings, and opt-in automatic recording.
The app icon, sidebar heading and active meeting menu-bar item use the ✍️ writing-hand logo.
The menu icon is a native monochrome template that follows macOS appearance,
redrawn in resources/writing-hand.svg with gaps that keep the pen distinct from
the hand at menu-bar size; the app icon retains the emoji's colors.
Open a file, drop media, paste a link, or enter a path/URL and click Transcribe.
Text appears incrementally. Copy is one click; Export defaults to timestamped text,
with plain text, SRT, WebVTT, and JSON available from its menu. Partial selection
and model/agent choices stay outside the primary path.

Live text follows the bottom automatically. Scroll up to read earlier text and
updates leave that position alone; return to the bottom to follow again. Saved
documents and notes open at the top. AppKit rewraps visible text as you resize
the window. The reader completes layout when you release the edge so the
scrollbar range stays stable as you read.
Meeting text uses shared prose paragraphs
rather than source/chunk rows; see [meeting usability](meeting-improvements.md).

The shell targets macOS 14.2 or later, using SwiftUI and Observation
([Apple API availability](https://developer.apple.com/documentation/observation/observable())).
The bundled capture transport also imports Core Audio tap APIs introduced in
14.2; the standalone native CLI has the same minimum.
Rust owns media selection, inference, merging, preferences, rendering, atomic
transcript delivery, and external notes. The Swift client launches the bundled
commands and presents their results. It contains no speech model or LLM client.

## Build and run

For everyday use, open **Applications → Fast Transcript**. Keep one installed
copy at `/Applications/Fast Transcript.app`; project/temporary bundles are build
artifacts. The app reserves one GUI instance per user before workspace bootstrap.
A second launch reopens the existing instance and exits without starting helpers,
capture or another watcher. CLI jobs retain their existing independent behavior.
Quit the installed app before deliberately testing another development build.

From a checkout with Rust, Swift 6, and macOS developer tools:

```bash
scripts/build_macos_app.sh
open 'target/desktop/Fast Transcript.app'
```

Use --debug for a faster development build, --hardened-runtime to exercise resource
entitlements with an ad-hoc identity, or --output APP_PATH to choose another
bundle location. The builder stages a complete app beside its destination,
checks the command version, copies the matching fscript executable,
and applies an ad-hoc signature. It replaces only a prior Fast Transcript bundle.
This is a local development build. Launching it while the app is already running
returns to that existing app. [Archive/signing/notarization packaging](macos-distribution.md)
provides verified developer artifacts and the credentialed distribution path;
real notarized acceptance remains open.

The checked-in resources/FastTranscript.icns is copied into every app bundle and
declared in Info.plist. Its source is AppBrand.symbol, the native color emoji.
To regenerate that artwork deliberately on macOS:

```bash
swiftc desktop/Sources/FastTranscriptApp/AppBrand.swift scripts/generate_macos_icon.swift -o /tmp/fscript-icon-generator
/tmp/fscript-icon-generator resources/FastTranscript.icns
```

Ordinary builds use the checked-in artwork, so the installed system font does not
change the packaged logo. The menu renders the same glyph as a template image
and retains its spoken recording/progress label for accessibility. Native SwiftUI
rendering was inspected beside system icons in light and dark appearances; a
pixel check confirmed grayscale output in both, while the app artwork stays colored.

Install FFmpeg/ffprobe and yt-dlp (or uv for the downloader fallback) as for the
CLI. SDK models also use the CLI's existing runtime setup. The native child
environment retains inherited settings and adds standard user/Homebrew/system
binary directories when Finder supplies a minimal PATH. Models are downloaded on
first transcription when needed, not during application startup or model selection.

## Shared operations

| GUI action | Noninteractive equivalent |
| --- | --- |
| Open/drop/paste/Transcribe | `fscript MEDIA --stream --json --output RESULT.json` |
| Last duration | Add `--last 5:00`. |
| Start/end | Add `--start 10:00 --end 15:00`. |
| Model picker | `fscript models --json`, `fscript models set NAME`. |
| Calendar names (gear menu) | `fscript calendar connect` / `disconnect`; refresh uses `calendar status --json`. |
| Agent picker | `fscript agents --json`, `fscript agents set NAME`. |
| Automatic meeting names (opt-in) | `fscript notes RESULT.json --title --agent NAME --json`. |
| Create notes | `fscript notes RESULT.json --output notes.md --json`. |
| Export transcript | `fscript export RESULT.json --format srt --output transcript.srt`. |
| Export notes | `fscript export notes.md --format markdown --output exported.md`. |
| Copy | Read the CLI-provided text; scripts can pipe `fscript export RESULT.json --format compact --stdout` to a clipboard tool. |
| Record calls automatically (gear/menu) | `fscript meeting auto enable` and one owned `fscript meeting watch --control --json`; disable saves the preference and finishes/stops that watcher. |
| Record/Stop meeting | `fscript meeting --control --json`; send JSONL start/stop requests. |
| Open last meeting | `fscript export SESSION/transcript.json --format json --stdout`. |
| Transcribe saved meeting audio | `fscript meeting transcribe SESSION --json`. |
| Cancel/Quit during work | Send SIGTERM to the CLI supervisor; owned helpers are reaped. |

Model choice saves the same preference used by the CLI. A FSCRIPT_MODEL_URL
environment override still wins and is identified in the model menu. Notes use
the installed agent's own login and configured model provider. Configure custom
agent commands through fscript; ordinary use requires only Create notes.

Optional [automatic meeting names](desktop-meetings.md#automatic-meeting-names) run in the background with a separately chosen agent. The app keeps one foreground job. Completed JSON transcripts and Markdown notes are
saved under ~/Library/Application Support/fast-transcript/desktop/UUID. Export
chooses another destination through the native Save dialog. The CLI creates these
files atomically. Cancel retains provisional text on screen, but does
not enable completed-document Copy, Export or notes. A transcript is only
successful after a completed event and zero process status.

FSCRIPT_APP_DATA_DIR overrides desktop output storage. FSCRIPT_APP_HELPERS points
to a directory containing fscript for development; normal bundles locate
Contents/Helpers. Existing CLI configuration/cache/runtime environment overrides
remain supported. Test settings must be isolated with FSCRIPT_CONFIG_FILE and
FSCRIPT_NOTES_CONFIG_FILE rather than changing the user's saved defaults.

## Process and protocol contract

Each CLIProcess owns one invocation with literal argv, closed stdin, separate
stdout/stderr, and asynchronous pipe reads. Cancellation signals the CLI
supervisor. One POSIX read delivers available bytes immediately; FileHandle's
read(upToCount:) waited for more bytes in the blocked-producer E2E check.

The JSONL decoder accepts arbitrary byte boundaries, including split UTF-8, and
checks version, job identity, sequence, event type, required snapshots, terminal
state, and process status. EOF alone cannot appear as success. The full protocol
is in [incremental-transcription.md](incremental-transcription.md).

Native drag transport accepts URL objects, URI strings, encoded ASCII URI bytes,
and plain text paths/links. File URLs become local paths before reaching the CLI.
Malformed URL bytes are rejected; Apple requires legal URL wire data
([URL initialization contract](https://developer.apple.com/documentation/foundation/url/init(datarepresentation:relativeto:isabsolute:))).

## GUI and CLI parity

Every new desktop operation needs a public `fscript` equivalent. On pushes and
pull requests, the desktop check inventories the Swift controls and publishes
a command table and the outstanding gaps in the GitHub Actions summary. The Rust
job checks examples against the same routing, argument and JSONL request parsers
used by the executable. The CLI and native suites exercise behavior with fixtures.

Run both checks locally from the repository root on macOS with Xcode installed.

```bash
bash scripts/run_swift_lint.sh scripts/lint_desktop_actions.swift
cargo test --locked --lib desktop_parity
```

1. Add a control and run the [scanner](../scripts/lint_desktop_actions.swift).
   It prints the file, line and key for each unmapped entry. The macOS pre-commit
   hook checks the staged Swift sources and inventory.
2. Add that key to [the inventory](../tests/desktop_actions.json). Reuse an
   operation only when its inputs, effects and output match. Each occurrence
   counts, including separate menu and toolbar controls.
3. Provide concrete argument examples without the executable name. Use
   whitespace-free example operands, put media after `--`, and cover both toggle
   states and each export format. A second line represents a JSONL request on
   the owned process's stdin or a termination signal. These are parser fixtures,
   never shell commands executed by the checker.
4. Link a regression test as `path#test_name` and include it in a CI suite.
   Compare the resulting output or saved state, including cancellation where
   relevant. Reviewers must verify that the referenced test exercises the same
   behavior. Parsing and test-name checks alone cannot prove that.
5. Reserve the scanner's exact presentation list for navigation, rendering and
   native window operations. For a new style of control, add a discovery fixture.
   SwiftSyntax tracks recognized source patterns and CaseIterable choices.
   Custom dispatch, runtime-generated options and changes inside a referenced
   handler require explicit review.

The strict check has no remaining exceptions. Use `fscript desktop --json` to inspect the automatic title and paste preferences and `fscript desktop --snooze SESSION` to answer an open silence reminder. CLI preference changes take effect on the next desktop launch. The current recording keeps running.

## Development checks

Use Xcode's developer toolchain for XCTest. Command Line Tools can build the app
but do not supply XCTest on the development machine. Setting DEVELOPER_DIR for a
command does not change the system's selected developer directory.

```bash
cargo build --locked
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer python3 scripts/test_desktop_client.py
```

Python, FFmpeg, and ffprobe are required. Twenty-four native checks cover the process
client, real CLI/batch parity, cancellation, native file-provider input, malformed
lifecycles, 500 randomized UTF-8 event fragmentation cases, and 500 file-path
transport cases, 500 hosting-window close/detachment cases, meeting capture/replay,
resource exclusion, and reopening with visible status windows. The window
regression creates only unshown test-process windows. The real CLI and FFmpeg run with a deterministic ASR worker;
these checks download no model and call no paid agent. Running swift test directly
skips fixture-dependent integration cases unless their environment is
supplied. macOS CI runs the full script and verifies the built app signature and
bundled command. See [desktop-validation.md](desktop-validation.md) for actual
GUI controls and local ONNX inference evidence.

Dictation acceptance is complete. The [meeting interface](desktop-meetings.md)
supports live capture, saved audio and recovery through the same CLI. Calendar/call
detection and stable distribution remain later milestones.

## Dictation

Hold the displayed global shortcut in any app and release to transcribe.
First use prepares the model and requests microphone authorization if needed;
speech is captured only while the app says Listening. Releasing during preparation
warms the model without starting a later unattended recording. Subsequent clips
reuse that model until cancellation, a model change, file/URL transcription, or
Quit. File/URL jobs remain the primary default flow.

At launch the app registers Control-Shift-Space, falling back to Control-Shift-D or Control-Shift-Period. A compact dark pill near
the bottom of the screen shows white status text, a small red microphone during
capture, and a spinner during processing. It never takes focus or intercepts
mouse clicks.
The indicator switches to Transcribing immediately on finish, including when
closing a toggle recording's main window, and disappears on completion/cancel.
If none is available, use File → Start dictation (Command-Shift-D).
Repeat to finish. Switching apps preserves toggle recording. Closing the main
window finishes toggle recording and leaves a held global shortcut alone.

Closing the window keeps the app and its prepared global shortcut available.
Reopening the app restores the shared workspace and completed transcript. Quit
cancels active work and shuts down owned workers. A native observer watches the
hosting window only: closing a menu or another panel must not finish recording.
This uses a primary window group and an explicit reopen action; a primary
[single Window scene normally quits when closed](https://developer.apple.com/documentation/swiftui/window).

Dictation leaves the current meeting, file, notes and Home selection intact.
It copies the text to the clipboard without opening a document in the reader.
Enable **Settings → Paste automatically** to send shortcut dictation to the
focused field in the original app. Keep that app in front until processing
finishes. If focus moves to another app or permission is missing, use ⌘V.
File → Start dictation only copies. The desktop app checks event-posting
access itself and requests it when you enable automatic paste.
The shared macOS paste function stays alive for 100 ms after posting the complete
chord so a short-lived CLI cannot exit before queued events are delivered. Copy
alone has no such wait. A sent status describes posting events, not readback from
an arbitrary text field; [native acceptance](native-paste-testing.md) verifies real
Paste callbacks and exact inserted text in a disposable receiver.

FSCRIPT_APP_PREFERENCES_SUITE isolates the small set of presentation preferences
for local GUI testing. It does not change CLI model or agent settings. See
[dictation validation](dictation-validation.md) for evidence and remaining gaps.

## Build identity and macOS grants

For development builds that retain permission identity across recompilation, use
an existing signing certificate, for example:

```sh
scripts/build_macos_app.sh --sign-identity 'Apple Development: Your Name (TEAMID)'
```

FSCRIPT_SIGNING_IDENTITY supplies the same option; an explicit flag overrides it.
The same identity signs the bundled CLI and the app, with nested code signed first
and verification completed before replacing the prior app. The script does not
create certificates or change any macOS permission. Without an identity it uses
ad-hoc signing, whose designated requirement is tied to that exact build; an
existing enabled permission entry may then refer to a previous code hash.
Do not diagnose that mismatch as a disabled user setting. See [Apple's code
identity explanation](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/).


Automatic meetings use an offer/accept protocol: an idle watcher leaves everyday
controls available; the app reserves the workspace and stops warm dictation before
accepting. The existing meeting decoder and presentation path handle both manual
and automatic sessions. The ✍️ menu remains while watching or reporting a disarmed
failure. See [automatic controls and acceptance](automatic-meetings.md#desktop-controls-and-acceptance).

## Workspace navigation

Meetings opens recording and saved audio. Transcribe accepts a file, link or
time range. Dropping media and File menu commands work from any idle page.
Settings contains automatic paste, speech model, notes agent and meeting options.
If a settings refresh fails, the last confirmed values stay visible. Retry in
Settings to check the current values. If registration of the global dictation
shortcut fails, use **Retry shortcut** or **File → Start dictation**.
Home keeps the current document accessible through Return to transcript.
Recording and reading use the full window.

History lists meetings from the desktop meetings folder by recording date.
Unreadable meeting files appear in Details alongside the readable recordings.
Use **Show folder** to inspect them, then **Retry** to refresh the list.
Opening a transcript reads the saved result. Transcribe audio runs recognition
on the selected folder when only the recording remains. File imports and
dictation clips are outside this meeting history.

Open last meeting selects the newest completed meeting with recognized speech
by recording date. Empty, interrupted and audio-only recordings remain in
History. If no meeting qualifies, the app opens History.

Meeting exports suggest the recording start in local time, the calendar title
(or Meeting), Transcript or Notes, and a short ID derived from the session folder.
The same meeting keeps its ID on reopening. The save panel adds the format
extension. Review the calendar title before sharing an exported file.

## Find text

In a completed transcript or its notes, use Edit → Find (Command-F).
The macOS find bar searches the full document, including speaker labels.
Command-G moves forward, Shift-Command-G moves backward and Escape closes the bar.
During live capture the reader keeps following incoming text.

Create notes is unavailable when the completed transcript has no recognized text.

## Local library and transcript review

Use **⌘K** or **Search library** to find a meeting, an imported file, a speaker, or a line in saved notes. The library scans the local desktop directory on demand and returns one result per document. The total covers the displayed folders’ direct files. Select a result to open its notes or jump to the nearest matching timed paragraph. Use ⌘F to find other occurrences. The CLI equivalents are `fscript library`, `fscript library --meetings` and `fscript library --latest`.

**Review** lists timed speech in a completed document. Select a passage, change its text or speaker, optionally rename every occurrence of that label or start a paragraph, then choose **Save edit**. Giving two labels the same name merges their displayed identity. The app opens the reviewed copy on subsequent visits. Original recordings and original JSON remain available in their session folder. Existing notes may need regeneration. Choose a template from the list menu beside the agent before creating notes.

After a gap of five minutes without recognized speech, Review marks the next passage **Long gap**. **Split before here** creates two transcript copies in the library. Verify the suggested boundary first. A gap can be caused by recognition failure. Both copies use original source time and the audio remains in the parent recording. See [review commands](control-cli.md#library-and-review).

## Listen to the recording

In a saved meeting, click inside a paragraph and choose **Play from selection**. The app plays the original recorded tracks, starting at that paragraph’s source timestamp. It highlights passages as the audio advances. Select either track or both before starting, and change speed while listening. Playback uses one minute of audio at a time, so there may be a short pause between windows. The source timing is paragraph-level. Some long paragraphs share the same underlying cue. Gaps in capture cannot be reconstructed. The command is [fscript play](control-cli.md#meeting-playback).

### Ask meetings

Type a question in the library (⌘K), then choose Ask meetings to inspect the matches locally. Send to agent explicitly sends the question and the displayed passages to the agent you choose. If the selection changes on disk, preview it again. Click an excerpt heading to open the transcript near the cited time. Check the quote and play the original to confirm what was said. The app checks the quote against the passage, but an agent can still interpret it incorrectly.

In Settings, use Personal vocabulary to add or remove spelling corrections for future local recognition. The app retires the idle dictation helper so the next clip uses the updated list. A rule replaces every matching phrase, so choose specific names and check ambiguous spellings before relying on automatic paste.

### Process several files

Choose File queue on the Transcribe screen to reopen the queue. Dropping local files together or selecting a folder opens it too. Review the list before pressing Start queue. Each successful file appears separately in Library. Move up next changes the waiting order. Pause finishes the active file. Retry puts a failed file back in the queue, then Start queue runs it. Removing rows leaves saved documents and sources in place. Single-file imports retain their existing range controls.

### Keep or archive audio

Open Library → Storage to review meeting audio usage. Filter by age to plan retention. Back up saves an additional copy. Archive saves and verifies a copy and then removes the two original PCM tracks. Choose a private external drive to free local space. Restore audio asks for the specific backup folder shown in Storage. Existing transcripts remain searchable throughout. Never disconnect the destination while a transfer is running.

### Check what is recording

The meeting header shows the microphone and system output names when available. Each time beside a device is the last saved audio position from the recording manifest, sampled every two seconds. The main clock shows elapsed recording time. A waiting or stationary Mac audio track can mean the output is idle. A device name alone does not guarantee that words are audible. Reconnection and coverage warnings still identify interrupted routes.

In `fscript meeting --control --json`, a ready source_status event may include a device display name. The capture helper checks the active device identity before providing it. Display names and hardware IDs are unnecessary for replay and are omitted from the meeting manifest.
