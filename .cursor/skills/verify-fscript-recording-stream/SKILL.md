---
name: verify-fscript-recording-stream
description: "Verify recording-stream when changing RecordingStream.swift or append, finish."
---

# Match each clip to its result

Only the processing clip can receive its result. A mismatched session can paste words from another clip.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py recording-stream --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[RecordingStream.swift](../../../desktop/Sources/FastTranscriptClient/RecordingStream.swift) · append, finish.
The guarded decision is `state == .processing(id), event.data.result != nil`. See [RecordingStream.tla](RecordingStream.tla)
for the transitions and `RecordingStreamSafety`. The extra bit records `wrongClip`.

Two distinct IDs and one active session. All envelope, sequence and result fields are valid. No worker crashes. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `true, event.data.result != nil`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in append, finish in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
