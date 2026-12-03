# Live speaker separation

This completes the fifth [meeting usability improvement](meeting-improvements.md).
The installed macOS app and matching CLI infer anonymous speaker labels while
recording. A persistent private native worker supplies timed voice boundaries;
the shared Rust meeting service owns audio-backed text attribution, prose,
exports and notes. Labels identify voices within a meeting, not real people.

## Execution path

`speakers/Package.swift` pins FluidAudio to revision
`6ef369d079500ea3360721cb83a5650e0247d721`, matching the inspected Homebrew SDK.
The private `FastTranscriptSpeakers` executable uses the SDK's stateful LS-EEND
DIHARD III model with a 500 ms step. Models and recurrent state stay loaded for
one meeting. The model supports up to ten anonymous speaker slots; labels identify
voices within that session, not real names or enrolled identities.

The worker accepts contiguous 16 kHz mono float PCM in requests of at most one
second. It explicitly declares that rate to the SDK, which resamples to the
model's 8 kHz input. Responses contain timed anonymous speaker turns, including
provisional turns. Returned turns are clipped to actual received audio and the
most recent sixty seconds; `replace_from_s` tells the caller which suffix to
replace. A finish request drains model context once. Input errors, premature EOF,
gaps, repeats and oversized requests fail instead of silently resetting identity.

This worker opens no capture devices, knows no transcript text, and stores neither
audio nor voice embeddings. It is an implementation detail, not another public
command. Public use remains `fscript meeting` and the app's Record meeting button.
The shared meeting service discovers the worker beside its own CLI binary or
in the adjacent `../libexec` directory for package-manager installations.
It resolves the CLI's real path first, so an ordinary `fscript` symlink also
finds the bundled private worker without an environment override.
`FSCRIPT_MEETING_SPEAKERS_BINARY` overrides that path for development and process
tests. A CLI installation without this private helper retains its existing
unlabeled reading view. The canonical installed app includes the worker.

Weights download locally on first use. `FSCRIPT_MEETING_SPEAKERS_MODEL_DIR` can
override the cache root; otherwise it is
`~/Library/Application Support/fast-transcript/speakers`. This cache is separate
from the existing offline diarization models. SDK code is pinned; the upstream
SDK downloads model assets from the model repository's default revision.

## Evidence and acceptance

The legacy `DiarizerManager.performCompleteDiarization` path failed the bounded
two-voice test: A and B were assigned the same identity, including within one
window. A stricter threshold did not solve it. The LS-EEND path distinguished
both voices and reused their identities on their return before the session ended.
The test uses public Portuguese speech and the public JFK fixture; no private
meeting is a test input. This establishes a local incremental diarization path,
not general accuracy across arbitrary meetings, overlapping speech or accents.

Build and validate without opening a capture device:

```bash
swift test --package-path speakers --scratch-path target/speakers-build
swift build --package-path speakers --scratch-path target/speakers-build --product FastTranscriptSpeakers
python3 scripts/test_live_speakers.py \
  --binary target/speakers-build/debug/FastTranscriptSpeakers \
  --model-dir /tmp/fscript-speakers-models \
  --report /tmp/fscript-live-speakers-report.json
```

The protocol properties cover 1,000 arrival sequences, rejected discontinuities,
bounded requests, fragmented UTF-8, terminal ownership and time clipping. The
real-model process check rejects invalid/oversized/incomplete input, handles an
empty session, and requires two identities before Finish, A/B/A/B identity
consistency, and a differential comparison of one-second and half-second audio
arrivals. Model download/loading is reported separately from request latency.
The report's CPU label describes the explicit CoreML compute configuration;
it is not a memory benchmark or a measured hardware-utilization claim.
First-use download/readiness uses the process check's 120-second watchdog;
subsequent invalid-input checks use the warmed cache and a 20-second timeout.
SDK download diagnostics may precede the worker's own failure diagnostic on
stderr. CI checks for that diagnostic without requiring it to be the first line;
stdout remains exclusively the versioned JSONL protocol.

The private update's `confirmed_frames` cursor is distinct from
`processed_frames`: receipt of audio does not establish completed model
predictions. The native worker converts the pinned SDK's `numFinalizedFrames`
using its configured prediction-frame duration to the transport's 16 kHz input
timeline, clamped to received audio. Finish confirms the exact retained cutoff.
Rust rejects confirmation beyond received audio, regression or disappearance
after a cursor has been supplied. Existing helpers without the optional field
remain valid for the control pipeline; the experimental canonical schedule treats
missing confirmation as zero coverage and can continue with unknown labels.

The candidate holds back two further seconds for short-gap reconciliation. Its
real-model differential gate checks that successive speaker updates preserve
labels in the confirmed prefix outside this holdback for both one-second and
half-second arrivals. A stalled optional detector cannot freeze speech: after
eight elapsed seconds without confirmed progress, with more than eight seconds
of unconfirmed source audio, the same schedule advances with unknown identity.
The process test supplies twenty seconds of actual fixture audio so it exercises
ongoing arrival beyond the eight-second window and two-second holdback.
It requires a cue ending after nine seconds; a new cue can legitimately start
before eight seconds because the recognizer retains half a second of left context.

The local pinned-model gate passed with confirmed-prefix comparisons enabled:
both voices remained persistent before Finish, and one-second versus half-second
arrivals agreed on 279/280 sampled timeline points. This validates the tested
speaker prefix policy; it does not establish complete meeting transcription
quality or held-out multi-speaker accuracy.

For local Swift tests, select full Xcode, which includes XCTest:
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path speakers --scratch-path target/speakers-build`.

## Shared meeting attribution

The Rust meeting worker starts the speaker process independently of ASR model
loading. Capture continues to save both original tracks. Speaker model setup
never delays the fast original ASR preview. Once speaker text is available,
the reading view uses it with two seconds of model context; provisional text and
speaker boundaries can revise. The speaker input is the synchronized, averaged
microphone/system signal, not a person identity inferred from a capture source.
There is one bounded in-flight JSONL request and a separate pipe writer, so a
helper that stops reading cannot block capture or prevent cancellation.

Recognition for the reading view covers received audio, including speech omitted
from coarse original ASR cue timestamps. Rust partitions it at voice changes and
pauses, with uncertain/overlapping regions left unlabeled. Each region is
recognized through the same loaded speech engine in windows of at most eight
seconds plus half a second of context. Stable windows are cached; the service
does not rerun the entire meeting prefix. Overlap merging respects speaker changes.
No words are divided according to guessed proportional timestamps.

Original channel `text` and `segments` remain diagnostic evidence. The shared
`conversation` carries person-labeled segments and prose paragraphs to the GUI,
exports and notes. Additional reading-view ASR compute is included in the reported
transcription total. Speaker-process inference and setup are not ASR timing.
The optional `speaker_diarization` identifies the backend and observed slot count.

A worker setup/inference/protocol failure emits a nonfatal `speaker_status` event
with `state: "unavailable"` and a message. Transcription and capture continue with
the original reading view; the desktop displays a warning. Setup has a 120-second
bound, requests have a 30-second bound, and cancellation kills the owned job tree.
Saved meeting transcription runs the same path without opening devices.

The Rust properties cover complete audio-region coverage and ambiguous overlap.
Process E2E checks independent PCM hashes for the recognized speaker regions,
unchanged full-channel evidence, one persistent worker, bounded contiguous PCM,
failure fallback and cancellation while the worker's stdin is blocked. Native
decoding checks that speaker failure is nonfatal and person labels are retained.

The complete real-ASR/local-diarization acceptance is available separately:

```bash
python3 scripts/test_live_meeting_speakers.py \
  --binary target/debug/fscript \
  --speakers-binary target/speakers-build/debug/FastTranscriptSpeakers \
  --model-dir /tmp/fscript-speakers-models \
  --report /tmp/fscript-live-meeting-speakers-report.json
```

It requires A/B/A/B labels before Stop and in the completed prose, speaker exports,
and raw-channel equivalence to independent batch inference on the exact saved PCM.
The public WAVs are explicitly paced capture transports, not native-device proof.

## Distribution

The app builder, macOS CLI release archive and macOS PyPI wheel use the same
`scripts/build_speaker_worker.py` builder. The app bundles the private executable
beside `fscript`, signs it before signing the app, and verifies matching
architecture, signing team, system-only dynamic dependencies and protocol.
FluidAudio's pinned source license and notice accompany each native distribution.
The public executable and Python console entrypoint remain only `fscript`.
The wheel repairs the private worker's execute bit when necessary.
Its platform tag is derived from the actual native binaries, not the build
Python's deployment target. macOS wheel compatibility tags use whole major
versions for macOS 11 and later, so a native 14.2 requirement is conservatively
tagged 15.0. App and standalone CLI builds retain their native 14.2 minimum.
See the primary [packaging tag implementation](https://github.com/pypa/packaging/blob/main/src/packaging/tags.py).

The native helper is macOS-specific. Linux builds retain ordinary transcription,
capture and unlabeled conversations. Building only the Rust crate also leaves
speaker labels unavailable until the helper is built and installed adjacent to
the CLI (or selected with the development environment override).

Packaging and `--version` do not initialize models or access capture devices.
The canonical installed app and normal shell entrypoint now include this worker;
see installed acceptance below.

The optimized hardened developer archive passed the full public A/B/A/B test
through an ordinary `fscript` symlink with the saved Ultra model's MPS backend:
two identities appeared before Stop, returning voices kept their IDs, both raw
channels matched independent batch inference on their saved PCM, and speaker
exports retained the labels. The native CPU model passed the same check earlier.
The installed macOS wheel also ran a real local-model meeting through its sole
public entrypoint with default private-worker discovery. These are public WAV
capture transports, not a new native-device capture claim.

## Installed GUI acceptance

On 2026-11-30 the actual Record meeting button in the optimized hardened app
started the public two-voice fixture with the saved Ultra/MPS model and packaged
worker discovery. A screenshot showed Speaker 1 and Speaker 2 in one prose reader
while recording was still active. The actual Stop meeting button completed the
session; the final document and reader showed Speaker 1 / Speaker 2 / Speaker 1 /
Speaker 2. The intermediate saved checkpoint also contained both identities.
The capture transports were public prerecorded WAVs; this acceptance did not
open native devices, identify real participants or establish general speech
accuracy. Earlier native simultaneous microphone/system delivery acceptance is
documented separately in [desktop meetings](desktop-meetings.md#native-audio-acceptance).

The isolated test app was quit and unregistered. The unmodified matching bundle
was installed at `/Applications/Fast Transcript.app`, with previous app/CLI bytes
backed up and existing preferences untouched. The normal `~/.local/bin/fscript`
now points to its bundled CLI. Reopening the canonical app preserved the Ultra
model, Codex agent, paste setting and last-meeting availability. Process
inspection found exactly one canonical GUI and no surviving capture or speaker
worker. Both bundled executables reported their expected versions; strict
signatures, native architecture and the absence of fixture environment settings
were verified before and after installation.

The remaining limits are recognition/model quality and the explicitly described
uncertain/overlapping speech behavior; this acceptance does not imply human names
or guaranteed identities across separate recordings.

## CI runner environment

The speaker protocol and real-model job uses the versioned `macos-15` ARM64
image with Xcode 26.3 selected explicitly. The pinned SDK requires Swift 6.0;
the image includes this newer toolchain even though its default is Xcode 16.4.
See GitHub's [supported runner images](https://github.com/actions/runner-images#available-images)
and [macOS 15 ARM toolchain inventory](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md#xcode).

This versioned image was selected after three `macos-latest` attempts
ended before execution with “The job was not acquired by Runner of type hosted
even after multiple attempts.” The exact stable-tag commit passed the same full
suite on the latest image. Architecture, pinned FluidAudio revision, protocol
properties and real-model acceptance checks are unchanged. The desktop/package
job continues to validate the current macOS image. A queued job is never counted
as successful acceptance.
