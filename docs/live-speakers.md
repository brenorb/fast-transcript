# Live speaker separation

This completes the fifth [meeting usability improvement](meeting-improvements.md).
The installed macOS app and matching CLI infer anonymous speaker labels while
recording. A persistent private native worker supplies timed voice boundaries;
the shared Rust meeting service owns audio-backed text attribution, prose,
exports and notes. Labels identify voices within a meeting, not real people.

## Execution path

`speakers/Package.swift` pins FluidAudio to revision
`6ef369d079500ea3360721cb83a5650e0247d721`, matching the inspected Homebrew SDK.
The private `FastTranscriptSpeakers` worker requests only system audio via
`system_only`. It receives contiguous 16 kHz mono samples in packets of at most
one second. Local microphone speech is transcribed independently and identified
by its source. Echo reconciliation runs before the reading view is published.

For the first 30 seconds LS-EEND DIHARD III supplies low-latency provisional
labels. In parallel, WeSpeaker builds persistent clusters in fixed ten-second
windows independent of packet boundaries. At three windows, WeSpeaker takes
over and revises the initial labels. Live updates replace at most 60 seconds.
The worker spools system samples to an anonymous temporary file for concurrent
positional reads during finalization. Closing the worker releases that file.

On Finish, calls under 30 seconds retain the short-call model. Longer sessions
run offline VBx on the entire system track. A successful pass replaces all
remote labels from time zero and reports `refined=true`. Empty output or an
offline model error keeps streaming turns. Committed recognition stays intact.
The microphone label does not identify individual people in the room.

It is an implementation detail, not another public
command. Public use remains `fscript meeting` and the app's Record meeting button.
The shared meeting service discovers the worker beside its own CLI binary or
in the adjacent `../libexec` directory for package-manager installations.
It resolves the CLI's real path first, so an ordinary `fscript` symlink also
finds the bundled private worker without an environment override.
`FSCRIPT_MEETING_SPEAKERS_BINARY` overrides that path for development and process
tests. A CLI installation without this private helper retains its existing
unlabeled reading view. The canonical installed app includes the worker.

Weights download locally on first use. `FSCRIPT_MEETING_SPEAKERS_MODEL_DIR`
overrides both caches. Otherwise LS-EEND uses the existing Fast Transcript
speakers cache and the embedding models use FluidAudio's default model cache.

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
The report records end-to-end request latency including IPC and Core ML work.
First-use download/readiness uses the process check's 120-second watchdog;
subsequent invalid-input checks use the warmed cache and a 20-second timeout.
SDK download diagnostics may precede the worker's own failure diagnostic on
stderr. CI checks for that diagnostic without requiring it to be the first line;
stdout remains exclusively the versioned JSONL protocol.

The private update's `confirmed_frames` cursor is distinct from
`processed_frames`: receipt of audio does not establish completed model
predictions. The native worker converts the initial model's `numFinalizedFrames`
using its configured prediction-frame duration to the transport's 16 kHz input
timeline, clamped to received audio. WeSpeaker confirms complete ten-second windows. Finish confirms the exact retained cutoff.
Rust rejects confirmation beyond received audio, regression or disappearance
after a cursor has been supplied. Existing helpers without the optional field
are treated as unconfirmed by the single schedule and can continue with unknown
labels. The bundled worker always reports the confirmation cursor.

The schedule holds back two further seconds for short-gap reconciliation. Its
real-model differential gate checks that successive speaker updates preserve
labels in the confirmed prefix outside this holdback for both one-second and
half-second arrivals. A stalled optional detector cannot freeze speech: after
fifteen elapsed seconds without progress on the new worker (eight on older workers), with more than eight seconds
of unconfirmed source audio, the same schedule advances with unknown identity.
The process test supplies twenty seconds of actual fixture audio so it exercises
ongoing arrival beyond the eight-second window and two-second holdback.
It requires a cue ending after nine seconds; a new cue can legitimately start
before eight seconds because the recognizer retains half a second of left context.

Saved audio is already complete, so speaker detection reads it independently of
recognition. Meanwhile the microphone, a single local voice, is recognized behind
the confirmed cursor, and `transcript.partial.json` advances with it. System audio
follows once its speaker boundaries are final. A stalled or failed detector lifts
this limit.

The local pinned-model gate passed with confirmed-prefix comparisons enabled:
both voices remained persistent before Finish, and one-second versus half-second
arrivals agreed on 279/280 sampled timeline points. This validates the tested
speaker prefix policy; it does not establish complete meeting transcription
quality or held-out multi-speaker accuracy.

For local Swift tests, select full Xcode, which includes XCTest:
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path speakers --scratch-path target/speakers-build`.

## Shared meeting attribution

The Rust service starts the speaker process independently of ASR loading.
Capture keeps saving both original tracks. The synchronized averaged signal
supplies speaker turns; a capture source is never treated as a person. One bounded
in-flight request and a separate pipe writer keep a blocked helper from blocking
capture or cancellation.

Each source's sole recognition schedule partitions actual PCM at known voice
regions, with an eight-second window, half-second audio context and a bounded
revisable tail. It covers received audio rather than guessing word ownership from
coarse ASR timestamps. The resulting records distinguish source from speaker,
retain stable IDs/revisions, and seal committed words. Late speaker responses
revise only identity metadata. A coarse cue spanning different or unknown voices
stays unattributed; no words are split by guessed proportional timing.

Channel evidence and the person-labeled reading view derive from those same
records. The GUI, export and notes share Rust's projection, with incremental live
edits and periodic full checkpoints. The speaker service has no ASR engine or
reading-text cache. Every ASR call is represented in the final work list; separate
speaker-model setup/inference is not added to ASR timing. See the
[timeline contract](transcript-timeline.md) and [accepted comparison](benchmarks/canonical-meetings-candidate-v4.md).

A setup/inference/protocol failure emits nonfatal `speaker_status` and the same
schedule continues with unknown identities. Setup has a 120-second bound,
requests have a 30-second bound, and cancellation kills the owned job tree.
Saved replay uses the same path without opening devices. Properties/process checks
cover complete audio regions, ambiguity, actual per-input PCM hashes, stable
committed words, bounded draft/cache, late identities without recognition, worker
ownership, failure fallback and blocked-pipe cancellation.

The complete real-ASR/local-diarization acceptance is available separately:

```bash
python3 scripts/test_live_meeting_speakers.py \
  --binary target/debug/fscript \
  --speakers-binary target/speakers-build/debug/FastTranscriptSpeakers \
  --model-dir /tmp/fscript-speakers-models \
  --report /tmp/fscript-live-meeting-speakers-report.json
```

It requires A/B/A/B labels before Stop and in the completed prose, speaker exports,
and canonical input equivalence to independent file inference on the exact saved PCM.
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

See the [dual-track speaker comparison](benchmarks/meeting-speaker-comparison.md) for results on a call with multiple remote voices.
