# Live speaker separation

This is the in-progress fifth [meeting usability improvement](meeting-improvements.md).
The installed app does not yet identify individual people. The first implementation
step is a persistent, private native worker; Rust meeting integration, attribution
of transcript words and desktop acceptance remain required before release.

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
Until integration is complete, neither currently invokes this worker.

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

## Remaining integration

The Rust meeting controller must own discovery, startup, cancellation and failure
of this worker, feed synchronized channel audio without delaying first text, and
retain raw source evidence. Coarse ASR cues that span different people need real
audio-backed splitting; labeling a whole thirty-second cue by its majority voice
does not satisfy the feature. Unknown or overlapping speech must not lose words.
The same conversation object must carry labels to exports, notes and the GUI.
Finally, bundle/distribute the private worker for CLI and app use, validate the
real-model full path, and exercise the GUI before marking this feature complete.
