# Hex chunking experiment

This benchmarks a boundary policy inside Fast Transcript's canonical pipeline;
it is not an application-versus-application or speech-model comparison. No
microphone/system capture devices open. The default app is unchanged.

The unmodified chunker and pause detector are pinned to Hex v3.6.1 in
`upstream.json`, with its MIT license. `oracle.rs` and `shim/` run that code
without Hex's application dependencies. Microphone gain is disabled, no call-app
speaker-floor hints are supplied, and VAD is held fixed with the control.
Those choices leave pause/hard-cut boundary decisions intact.

Feed the oracle 20 ms PCM blocks. Every cut records both its audio endpoint and
the audio cursor at which the decision became available. An experimental
schedule may consume a cut only at that cursor; a precomputed plan cannot give
recognition future audio. Stop-only tails remain Stop-only. The experiment
preserves our acoustic speaker partitions, model, raw audio and timeline
projection; it does not replace them with Hex's You/Them presentation.

## Predeclared comparison

Use the existing complete public Portuguese/JFK utterances and alternating,
echo, overlap, pauses and 336-second long cases. Run a fresh current control
alongside the candidate on the same device with the same cached ASR/speaker
models, sequentially without competing model/build activity. Record every ASR
request, cold launch to first text, reported model load, warm request latency,
latest-cue age and changed-text gap separately, Stop latency, word/speaker-word
errors, labeled coverage, and wire traffic. Held-out third-voice quality is
separate. Setup/compilation/downloads are outside inference timers.

Automatic adoption requires no aggregate word/speaker-word regression, at most
one extra word error per short case, labeled coverage within one percentage
point, first text/latest-cue age/Stop within 0.5 seconds of control, and at least
30% fewer ASR calls and processed samples on alternating and long cases. Report
failures and individual tradeoffs; do not present one observation as a statistical
speedup. A failed gate can justify a narrower follow-up, not moving its threshold.

No new public command or everyday flag is introduced by this experiment.
