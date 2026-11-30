# Live speaker separation

This is the in-progress fifth [meeting usability improvement](meeting-improvements.md).
The installed app does not yet identify individual people. The first implementation
step is a persistent, private native worker. The shared Rust meeting service now
has speaker process ownership and audio-backed attribution; default app/CLI
packaging and desktop acceptance remain required before release.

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
The shared meeting service discovers the worker beside its own CLI binary.
`FSCRIPT_MEETING_SPEAKERS_BINARY` overrides that path for development and process
tests. A CLI installation without this private helper retains its existing
unlabeled reading view. The installed app has not yet been rebuilt with it.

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

## Remaining release work

Bundle/distribute the private worker for CLI and app use and exercise the GUI
before marking this feature complete. The installed app remains at the first four
completed usability improvements until the full integration is accepted.
