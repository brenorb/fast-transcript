# Fast Transcript state machines

[User flows](user-flows.md) · [Reproduced failures](verification-findings.md) · [CLI and maintainer baseline](#inherited-cli-and-maintainer-baseline)

The new checks cover **45 decisions** in the product and its support tools at
`6909826`. Each row links to the implementation, the subsystem skill and the
reachable statechart. Each skill gives the boundary of one safety claim.
The inherited 22 skills add 27 models based on earlier code. Count models
separately from subsystems. A single subsystem can have multiple state machines.

## Run locally

Use Python 3.11+, Java 21 and the [TLA+ 1.7.4 release JAR](https://github.com/tlaplus/tlaplus/releases/tag/v1.7.4).
The runner checks its SHA-256 and invokes TLC 2.19 in an isolated directory.
TLC explores the reachable states including alternative event orders, which matter
when a stop, focus change or cancellation races an asynchronous callback.

```sh
export JAVA=/opt/homebrew/opt/openjdk@21/bin/java
export TLA2TOOLS="$HOME/.agents/vendor/tla/tla2tools.jar"
python3 scripts/check-flows.py paste --mutate
python3 scripts/check-flows.py --legacy --mutate
```

Adjust the two paths for other installations. With no flags the checker runs
the new models. With `--legacy` it also runs the inherited defaults and the
wheel filename profile. Three **KNOWN VIOLATION** results are expected.
An unexpected violation, a disappeared expected failure, drift in a bound
source file or a surviving mutation returns a nonzero status.

### What the results mean

* The state count is the number of distinct states TLC reached. Repetition
  is possible within a finite graph. Every model lists its own assumptions.
  No progress guarantee, scheduler fairness or general proof of Rust or Swift
  correctness follows from these counts.
* Each new source binding records the exact file hash, reviewed guard and
  replacement. The negative check edits a temporary copy of that file, maps
  the exact edit to the corresponding TLA+ branch and expects the named
  invariant to break. It reruns the clean model. This mapping is manual.
  It does not execute the altered program or infer a new model from a diff.
  Two independent native mutation replays are detailed in the findings.
* For an edit, check the guard, surrounding writes, callers and suspension
  points. Replay a failing path against real code before calling it a product
  bug. Update the mapping, negative example and sync commit only after review.
  Use pstack `/maintain-formal-verification-skill` to catch up after drift.
  Use `/statechart` on each TLA+ result. [Rebuild the diagrams](user-flows.md#rebuild-a-diagram).

## Source map

### Launch and workspace ownership

| Subsystem skill | Decision in source | States | Chart |
|---|---|---:|---|
| [Launch a single desktop owner](../.cursor/skills/verify-fscript-lease/SKILL.md) | [SingleApplication.swift L18](../desktop/Sources/FastTranscriptApp/SingleApplication.swift#L18) | 4 | [SVG](statecharts/flows/Lease.svg) · [Mermaid](statecharts/flows/Lease.mmd) |
| [Resolve app startup once](../.cursor/skills/verify-fscript-startup/SKILL.md) | [SingleApplication.swift L59](../desktop/Sources/FastTranscriptApp/SingleApplication.swift#L59) | 3 | [SVG](statecharts/flows/Startup.svg) · [Mermaid](statecharts/flows/Startup.mmd) |
| [Open media while the app starts](../.cursor/skills/verify-fscript-bootstrap/SKILL.md) | [Workspace.swift L218](../desktop/Sources/FastTranscriptApp/Workspace.swift#L218) | 5 | [SVG](statecharts/flows/Bootstrap.svg) · [Mermaid](statecharts/flows/Bootstrap.mmd) |
| [Keep dictation separate from a meeting](../.cursor/skills/verify-fscript-workspace/SKILL.md) | [Workspace.swift L685](../desktop/Sources/FastTranscriptApp/Workspace.swift#L685) | 4 | [SVG](statecharts/flows/Workspace.svg) · [Mermaid](statecharts/flows/Workspace.mmd) |
| [Cancel while the helper launches](../.cursor/skills/verify-fscript-process/SKILL.md) | [CLIProcess.swift L52](../desktop/Sources/FastTranscriptClient/CLIProcess.swift#L52) | 6 | [SVG](statecharts/flows/Process.svg) · [Mermaid](statecharts/flows/Process.mmd) |
| [Stop a supervised recording](../.cursor/skills/verify-fscript-supervisor/SKILL.md) | [job.rs L94](../src/job.rs#L94) | 5 | [SVG](statecharts/flows/Supervisor.svg) · [Mermaid](statecharts/flows/Supervisor.mmd) |

### Dictate into another app

| Subsystem skill | Decision in source | States | Chart |
|---|---|---:|---|
| [Filter repeated shortcut events](../.cursor/skills/verify-fscript-shortcut/SKILL.md) | [shortcut.rs L15](../src/shortcut.rs#L15) | 5 | [SVG](statecharts/flows/Shortcut.svg) · [Mermaid](statecharts/flows/Shortcut.mmd) |
| [Hold to dictate](../.cursor/skills/verify-fscript-dictation/SKILL.md) | [DictationController.swift L146](../desktop/Sources/FastTranscriptApp/DictationController.swift#L146) | 10 | [SVG](statecharts/flows/Dictation.svg) · [Mermaid](statecharts/flows/Dictation.mmd) |
| [Protect an active microphone clip](../.cursor/skills/verify-fscript-recorder/SKILL.md) | [recording.rs L234](../src/recording.rs#L234) | 8 | [SVG](statecharts/flows/Recorder.svg) · [Mermaid](statecharts/flows/Recorder.mmd) |
| [Match each clip to its result](../.cursor/skills/verify-fscript-recording-stream/SKILL.md) | [RecordingStream.swift L52](../desktop/Sources/FastTranscriptClient/RecordingStream.swift#L52) | 7 | [SVG](statecharts/flows/RecordingStream.svg) · [Mermaid](statecharts/flows/RecordingStream.mmd) |
| [Check Accessibility without prompting](../.cursor/skills/verify-fscript-access/SKILL.md) | [clipboard.rs L40](../src/clipboard.rs#L40) | 7 | [SVG](statecharts/flows/Access.svg) · [Mermaid](statecharts/flows/Access.mmd) |
| [Paste into the original app](../.cursor/skills/verify-fscript-paste/SKILL.md) | [DictationPaste.swift L103](../desktop/Sources/FastTranscriptApp/DictationPaste.swift#L103) | 33 | [SVG](statecharts/flows/Paste.svg) · [Mermaid](statecharts/flows/Paste.mmd) |

### Record manually or on a call

| Subsystem skill | Decision in source | States | Chart |
|---|---|---:|---|
| [Confirm a call before offering it](../.cursor/skills/verify-fscript-calls/SKILL.md) | [calls.rs L154](../src/calls.rs#L154) | 3 | [SVG](statecharts/flows/Calls.svg) · [Mermaid](statecharts/flows/Calls.mmd) |
| [Accept a call once](../.cursor/skills/verify-fscript-automatic/SKILL.md) | [meeting_watch.rs L144](../src/meeting_watch.rs#L144) | 11 | [SVG](statecharts/flows/Automatic.svg) · [Mermaid](statecharts/flows/Automatic.mmd) |
| [Stop automatic recording during admission](../.cursor/skills/verify-fscript-admission/SKILL.md) | [AutomaticMeetingController.swift L69](../desktop/Sources/FastTranscriptApp/AutomaticMeetingController.swift#L69) | 6 | [SVG](statecharts/flows/Admission.svg) · [Mermaid](statecharts/flows/Admission.mmd) |
| [Prevent overlapping automatic sessions](../.cursor/skills/verify-fscript-watch-stream/SKILL.md) | [MeetingWatchStream.swift L47](../desktop/Sources/FastTranscriptClient/MeetingWatchStream.swift#L47) | 5 | [SVG](statecharts/flows/WatchStream.svg) · [Mermaid](statecharts/flows/WatchStream.mmd) |
| [Start and stop a meeting](../.cursor/skills/verify-fscript-meeting/SKILL.md) | [MeetingController.swift L76](../desktop/Sources/FastTranscriptApp/MeetingController.swift#L76) | 11 | [SVG](statecharts/flows/Meeting.svg) · [Mermaid](statecharts/flows/Meeting.mmd) |
| [Finish only after saving audio](../.cursor/skills/verify-fscript-meeting-stream/SKILL.md) | [MeetingStream.swift L152](../desktop/Sources/FastTranscriptClient/MeetingStream.swift#L152) | 7 | [SVG](statecharts/flows/MeetingStream.svg) · [Mermaid](statecharts/flows/MeetingStream.mmd) |
| [Use calendar names with permission](../.cursor/skills/verify-fscript-calendar/SKILL.md) | [calendar.rs L436](../src/calendar.rs#L436) | 8 | [SVG](statecharts/flows/Calendar.svg) · [Mermaid](statecharts/flows/Calendar.mmd) |

### Capture, save and recover audio

| Subsystem skill | Decision in source | States | Chart |
|---|---|---:|---|
| [Share a single recording cutoff](../.cursor/skills/verify-fscript-capture/SKILL.md) | [meeting_capture.rs L44](../src/meeting_capture.rs#L44) | 9 | [SVG](statecharts/flows/Capture.svg) · [Mermaid](statecharts/flows/Capture.mmd) |
| [Align device time](../.cursor/skills/verify-fscript-clock/SKILL.md) | [clocked_pcm.rs L48](../src/clocked_pcm.rs#L48) | 5 | [SVG](statecharts/flows/Clock.svg) · [Mermaid](statecharts/flows/Clock.mmd) |
| [Finish a fragmented audio stream](../.cursor/skills/verify-fscript-pcm/SKILL.md) | [pcm_stream.rs L33](../src/pcm_stream.rs#L33) | 5 | [SVG](statecharts/flows/Pcm.svg) · [Mermaid](statecharts/flows/Pcm.mmd) |
| [Recover a meeting audio device](../.cursor/skills/verify-fscript-routes/SKILL.md) | [meeting_store.rs L332](../src/meeting_store.rs#L332) | 5 | [SVG](statecharts/flows/Routes.svg) · [Mermaid](statecharts/flows/Routes.mmd) |
| [Close a durable recording](../.cursor/skills/verify-fscript-storage/SKILL.md) | [meeting_store.rs L384](../src/meeting_store.rs#L384) | 9 | [SVG](statecharts/flows/Storage.svg) · [Mermaid](statecharts/flows/Storage.mmd) |
| [Recover an interrupted meeting](../.cursor/skills/verify-fscript-recovery/SKILL.md) | [meeting_store.rs L463](../src/meeting_store.rs#L463) | 6 | [SVG](statecharts/flows/Recovery.svg) · [Mermaid](statecharts/flows/Recovery.mmd) |
| [Open the last meeting with speech](../.cursor/skills/verify-fscript-history/SKILL.md) | [MeetingHistory.swift L53](../desktop/Sources/FastTranscriptApp/MeetingHistory.swift#L53) | 9 | [SVG](statecharts/flows/History.svg) · [Mermaid](statecharts/flows/History.mmd) |

### Read speech while it changes

| Subsystem skill | Decision in source | States | Chart |
|---|---|---:|---|
| [Close the speaker analysis stream](../.cursor/skills/verify-fscript-speaker-protocol/SKILL.md) | [Protocol.swift L35](../speakers/Sources/SpeakerProtocol/Protocol.swift#L35) | 4 | [SVG](statecharts/flows/SpeakerProtocol.svg) · [Mermaid](statecharts/flows/SpeakerProtocol.mmd) |
| [Associate speaker replies with audio](../.cursor/skills/verify-fscript-speaker-worker/SKILL.md) | [speakers.rs L174](../src/meetings/speakers.rs#L174) | 6 | [SVG](statecharts/flows/SpeakerWorker.svg) · [Mermaid](statecharts/flows/SpeakerWorker.mmd) |
| [Avoid assigning overlapping voices](../.cursor/skills/verify-fscript-attribution/SKILL.md) | [attribution.rs L46](../src/meetings/attribution.rs#L46) | 5 | [SVG](statecharts/flows/Attribution.svg) · [Mermaid](statecharts/flows/Attribution.mmd) |
| [Commit speech only behind the stable boundary](../.cursor/skills/verify-fscript-recognition/SKILL.md) | [schedule.rs L99](../src/meetings/schedule.rs#L99) | 4 | [SVG](statecharts/flows/Recognition.svg) · [Mermaid](statecharts/flows/Recognition.mmd) |
| [Keep committed recognition intact](../.cursor/skills/verify-fscript-timeline/SKILL.md) | [timeline.rs L96](../src/transcript/timeline.rs#L96) | 5 | [SVG](statecharts/flows/Timeline.svg) · [Mermaid](statecharts/flows/Timeline.mmd) |
| [Apply a live transcript update](../.cursor/skills/verify-fscript-reading-changes/SKILL.md) | [ReadingChanges.swift L34](../desktop/Sources/FastTranscriptClient/ReadingChanges.swift#L34) | 5 | [SVG](statecharts/flows/ReadingChanges.svg) · [Mermaid](statecharts/flows/ReadingChanges.mmd) |
| [Replay meeting edits once](../.cursor/skills/verify-fscript-observer/SKILL.md) | [meeting_observer.py L26](../scripts/meeting_observer.py#L26) | 5 | [SVG](statecharts/flows/Observer.svg) · [Mermaid](statecharts/flows/Observer.mmd) |
| [Stabilize live words](../.cursor/skills/verify-fscript-draft/SKILL.md) | [LiveMeetingDraft.swift L28](../desktop/Sources/FastTranscriptApp/LiveMeetingDraft.swift#L28) | 3 | [SVG](statecharts/flows/Draft.svg) · [Mermaid](statecharts/flows/Draft.mmd) |
| [Coalesce live paragraph changes](../.cursor/skills/verify-fscript-layout/SKILL.md) | [Workspace.swift L610](../desktop/Sources/FastTranscriptApp/Workspace.swift#L610) | 4 | [SVG](statecharts/flows/Layout.svg) · [Mermaid](statecharts/flows/Layout.mmd) |
| [Read earlier speech while recording](../.cursor/skills/verify-fscript-live-reader/SKILL.md) | [TranscriptReader.swift L165](../desktop/Sources/FastTranscriptApp/TranscriptReader.swift#L165) | 5 | [SVG](statecharts/flows/LiveReader.svg) · [Mermaid](statecharts/flows/LiveReader.mmd) |
| [Search a saved transcript](../.cursor/skills/verify-fscript-saved-reader/SKILL.md) | [SearchableDocument.swift L12](../desktop/Sources/FastTranscriptApp/SearchableDocument.swift#L12) | 4 | [SVG](statecharts/flows/SavedReader.svg) · [Mermaid](statecharts/flows/SavedReader.mmd) |

### Transcribe, summarize and export

| Subsystem skill | Decision in source | States | Chart |
|---|---|---:|---|
| [Select part of a recording](../.cursor/skills/verify-fscript-media-range/SKILL.md) | [media_range.rs L24](../src/media_range.rs#L24) | 5 | [SVG](statecharts/flows/MediaRange.svg) · [Mermaid](statecharts/flows/MediaRange.mmd) |
| [Transcribe a file or link](../.cursor/skills/verify-fscript-media/SKILL.md) | [Workspace.swift L460](../desktop/Sources/FastTranscriptApp/Workspace.swift#L460) | 8 | [SVG](statecharts/flows/Media.svg) · [Mermaid](statecharts/flows/Media.mmd) |
| [Detect a truncated event](../.cursor/skills/verify-fscript-framing/SKILL.md) | [JSONLines.swift L19](../desktop/Sources/FastTranscriptClient/JSONLines.swift#L19) | 5 | [SVG](statecharts/flows/Framing.svg) · [Mermaid](statecharts/flows/Framing.mmd) |
| [Keep media jobs separate](../.cursor/skills/verify-fscript-transcript-stream/SKILL.md) | [TranscriptStream.swift L69](../desktop/Sources/FastTranscriptClient/TranscriptStream.swift#L69) | 5 | [SVG](statecharts/flows/TranscriptStream.svg) · [Mermaid](statecharts/flows/TranscriptStream.mmd) |
| [Read a completed transcript for notes](../.cursor/skills/verify-fscript-document-input/SKILL.md) | [notes_input.rs L93](../src/notes_input.rs#L93) | 4 | [SVG](statecharts/flows/DocumentInput.svg) · [Mermaid](statecharts/flows/DocumentInput.mmd) |
| [Create notes from a transcript](../.cursor/skills/verify-fscript-notes/SKILL.md) | [notes.rs L90](../src/notes.rs#L90) | 7 | [SVG](statecharts/flows/Notes.svg) · [Mermaid](statecharts/flows/Notes.mmd) |
| [Export a saved document](../.cursor/skills/verify-fscript-export/SKILL.md) | [Workspace.swift L810](../desktop/Sources/FastTranscriptApp/Workspace.swift#L810) | 9 | [SVG](statecharts/flows/Export.svg) · [Mermaid](statecharts/flows/Export.mmd) |

### Distribute the desktop app

| Subsystem skill | Decision in source | States | Chart |
|---|---|---:|---|
| [Notarize a Mac archive](../.cursor/skills/verify-fscript-packaging/SKILL.md) | [package_macos_app.py L38](../scripts/package_macos_app.py#L38) | 6 | [SVG](statecharts/flows/Packaging.svg) · [Mermaid](statecharts/flows/Packaging.mmd) |

## Related state outside the checked decisions

The review groups related state by owner. Here are additional transitions
that a guard-level model does not exercise end to end.

| Owner | Other implicit state and limits |
|---|---|
| [Workspace](../desktop/Sources/FastTranscriptApp/Workspace.swift) | Home, selection, document and notes panes, active job, model and agent preferences, saved audio fallback and cancellation. Export checks admission after the save panel, not concurrent document replacement or filename collisions. |
| [Application](../desktop/Sources/FastTranscriptApp/FastTranscriptApp.swift) | Peer election, routing another launch, menu bar indicator, hiding a window, quitting and releasing resources. The lease and startup checks assume functioning OS APIs. |
| [Reader](../desktop/Sources/FastTranscriptApp/SearchableDocument.swift) | Attachment, size changes, find bar and selection, layout while dragging and final rewrap. The saved-reader model checks Find focus. Native tests cover geometry separately. |
| [Recording](../src/recording.rs) | Deferred model load, warm reuse, control EOF, retry and shutdown. The recorder check concerns duplicate starts. Permission sampling and posting events cannot establish what a third-party application inserts. |
| [Capture](../src/meeting_capture.rs) | Independent source generation, reopen and retry, queue drain, watchdog, cutoff padding and track failure. Platform taps and clocks remain external. |
| [Meeting orchestration](../src/meetings.rs) | Live and saved sources, speaker fallback, checkpoint, final recognition and publication. The transport checks assume valid payloads except the particular field under test. |
| [Timeline projection](../src/transcript/live.rs) | Incremental cache, echo selection, cue sorting, paragraph splice and canonical replacement. Schedule and revision gates do not establish transcription quality or exact echo decisions. |
| [CLI dispatch](../src/control.rs) | Model selection, control actions, range resolution, agent discovery, notes input and copy or export. The historical parser check predates the unified dispatcher. |
| [Helper lifecycle](../src/engine.rs) | Runtime discovery, model cache, worker bootstrap, request reuse and shutdown. Environment changes, external downloads and inference quality remain outside the finite models. |
| [Packaging](../scripts/package_macos_app.py) | Bundle staging, signing, notarization and archive publication. The receipt decision is checked independently from Apple and registry services. |

Uncommitted local SDK/runtime work, experiments and external repositories
are outside the reviewed revision. This is a source inventory with bounded
checks, not a completeness proof for arbitrary implicit program state.

## Inherited CLI and maintainer baseline

Imported from `codex/cli-state-machines` at `18cf4c6`. All default
configurations were rerun. The prose and source references below describe
the original snapshot. In particular, CLI dispatch, workers, delivery, build
discovery, release workflows and wheel packaging have evolved. Rerunning
these models alone does not revalidate their correspondence to current code.
The three findings above were independently replayed. The historical
references to “main” below refer to the original review.

Reviewed main at `7562797c4462045c2a3edc2ceaf9595ed6a5d626` and Homebrew's `v1.1.3` at `751f294296a0034360231d6acfe9cf3c700cb0a8`. The public Rust binary, Python console script and `python -m fscript` reach the same application. The tap's release checks are indexed in [homebrew-tap](https://github.com/brenorb/homebrew-tap/blob/codex/cli-state-machines/docs/state-machines.md).

| Subsystem | Commands and source | Model and charts |
| --- | --- | --- |
| Arguments and dispatch | `src/main.rs`, `src/lib.rs`, `src/app.rs`, `src/cli.rs`. Transcribe media, no-argument introduction, `help`, `help manual`, `--help`, `--version`, `--manual`, `--man-page`, `--list-models` and settings dispatch. | Main uses Clap after normalizing optional values. The cited release uses a manual scanner. [Arguments](../.cursor/skills/verify-fscript-cli-arguments/SKILL.md) |
| Local media and stdin | `src/input.rs`, `src/audio.rs` and `src/app.rs`. Open a path or spool stdin, probe and normalize, clean up temporary media. | Main recognizes stdin and gives helper programs absolute paths. [Input](../.cursor/skills/verify-fscript-input/SKILL.md) · [Piped media chart](statecharts/input.md) |
| Remote media | `src/app.rs` and `src/remote.rs`. Read metadata, try manual subtitles when permitted, or download audio and transcribe. | [Remote input](../.cursor/skills/verify-fscript-remote/SKILL.md) · [Remote media chart](statecharts/remote.md) |
| Saved defaults and model selection | `--set-default-model`, `--get-default-model`, `--reset-default-model`. `src/settings.rs`, `src/model_catalog.rs`, `src/cli.rs` and `src/model.rs`. | Main adds saved preferences below explicit flags and the environment override. Catalog listing is a one-shot read of model metadata. [Settings](../.cursor/skills/verify-fscript-settings/SKILL.md) |
| Model cache and engine startup | `src/model.rs` and `src/engine.rs`. Select an installed model, download, stage and install a bundle, or launch an SDK worker. | The cited release can remove an installed bundle before its replacement is validated. [Cache](../.cursor/skills/verify-fscript-cache/SKILL.md) |
| Python ASR worker | `src/engine.rs` and `src/python_worker.py`. Process startup, readiness, request/reply ordering, temporary request media and teardown. | Main adds Python SDK inference beside native ONNX. [Worker](../.cursor/skills/verify-fscript-worker/SKILL.md) |
| Audio chunks and transcript stitching | `src/transcribe.rs`, `src/inference.rs` and `src/transcript.rs`. Prepare ranges, infer, offset timestamps, merge overlap, and complete or abort. | [Chunking](../.cursor/skills/verify-fscript-chunking/SKILL.md) |
| Speaker detection and assignment | `src/diarization.rs` and `src/transcribe.rs`. Invoke optional FluidAudio, handle failure and no speech, or assign speakers. | [Diarization](../.cursor/skills/verify-fscript-diarization/SKILL.md) · [Speaker detection chart](statecharts/speakers.md) |
| Transcript rendering | `src/output.rs` and `src/types.rs`. Clean repeated words, accumulate speaker turns, and choose JSON, text, SRT or VTT. | An initial unlabeled turn can inherit a zero timestamp on both revisions. [Rendering](../.cursor/skills/verify-fscript-rendering/SKILL.md) · [Timestamp chart](statecharts/speaker-timestamps.md) |
| Transcript delivery | `src/app.rs` and `src/delivery.rs`. Choose the file or stdout, stage and commit output, report its path, handle closed pipes. | Main stages replacement. The cited release writes directly to the destination. [Delivery](../.cursor/skills/verify-fscript-delivery/SKILL.md) · [Save and stdout chart](statecharts/delivery.md) |
| Diagnostics and progress | `src/progress.rs`, `src/diagnostics.rs` and `src/app.rs`. Select a progress mode, stop the spinner, and restore the previous quiet scope. | [Progress](../.cursor/skills/verify-fscript-progress/SKILL.md) |
| Python CLI and wheel | `python/fscript/{__main__,_cli}.py`, `setup.py`, `pyproject.toml`, and `scripts/build_pypi_wheel.py`. Locate and execute the binary, propagate its exit, stage the wheel. | [Python package](../.cursor/skills/verify-fscript-python-package/SKILL.md) |

`src/types.rs` defines the application state and result payloads used by these flows. The compiled Rust binary is the Cargo entrypoint. The package exports the same binary through Homebrew and uses a small Python wrapper on PyPI.

### Maintainer commands

| Entrypoints | State and verification |
| --- | --- |
| `scripts/render_diarized_transcript_script.py` | Skip invalid turns, group consecutive speakers, flush the final turn. [Renderer](../.cursor/skills/verify-fscript-script-renderer/SKILL.md) |
| `scripts/generate_man_page.py` | Parse offline manual sections and fences, then generate or check roff. [Man page](../.cursor/skills/verify-fscript-manpage/SKILL.md) |
| `scripts/prepare_asr_benchmarks.py`, `scripts/prepare_tedx_pt_benchmark.py` | Prepare references and metadata, partition audio, and construct a suite. [Benchmark preparation](../.cursor/skills/verify-fscript-benchmark-preparation/SKILL.md) |
| `scripts/benchmark_asr.py` | Run worker handshake and cold/warm measurements, save or resume measured cases. [Benchmark runner](../.cursor/skills/verify-fscript-benchmark-runner/SKILL.md) |
| `scripts/validate_asr_benchmark.py`, `scripts/rescore_transcription_benchmarks.py`, `scripts/report_asr_benchmark.py` | Select references, validate and rescore runs, and gate the report. [Benchmark reporting](../.cursor/skills/verify-fscript-benchmark-reporting/SKILL.md) |
| `scripts/benchmark_english_transcription.py`, `scripts/benchmark_transcription_engines.py`, `examples/benchmark_asr_onnx.rs`, `examples/benchmark_resident_onnx.rs` | Stage historical benchmark warmup, measurement, and output acceptance. [Historical benchmarks](../.cursor/skills/verify-fscript-historical-benchmarks/SKILL.md) |
| `scripts/install-git-hooks.sh` and `.githooks/pre-commit` | Register the formatter hook and reject staged Rust changes that fail formatting. [Git hooks](../.cursor/skills/verify-fscript-git-hooks/SKILL.md) |
| `build.rs` | Gate Apple linker search, enumerate developer roots and report paths with the runtime archive. [Build discovery](../.cursor/skills/verify-fscript-build-discovery/SKILL.md) |
| `.github/workflows/release.yml` and `.github/workflows/ci.yml` | Build archives and wheels, check and smoke-test them, then gate publication on tags and successful matrix jobs. CI checks formatting, the man page, the crate dry run and wheel parity. [Release](../.cursor/skills/verify-fscript-release/SKILL.md) · [Wheel staging](../.cursor/skills/verify-fscript-python-package/SKILL.md) |
| `fuzz/fuzz_targets/cli_args.rs` and `.github/workflows/fuzz.yml` | On manual dispatch, the test target converts input into bounded argument lists. [Parser harness](../.cursor/skills/verify-fscript-parser-harness/SKILL.md) |

The source comparison covers tracked Rust and Python entrypoints, scripts, manifests, Cargo examples, hooks and workflow commands. The checks exercise bounded models with fixture files, child-process doubles or existing tests. Model inference quality, hosted media, registries, external tools and operating-system primitives remain outside the checked properties.
