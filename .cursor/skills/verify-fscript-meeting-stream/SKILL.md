---
name: verify-fscript-meeting-stream
description: "Verify meeting-stream when changing MeetingStream.swift or append, finish."
---

# Finish only after saving audio

Completion requires the saved or restored audio event. Premature success would advertise unrecoverable work.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py meeting-stream --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[MeetingStream.swift](../../../desktop/Sources/FastTranscriptClient/MeetingStream.swift) · append, finish.
The guarded decision is `guard audioSaved, modelReady, !recognitionFailed`. See [MeetingStream.tla](MeetingStream.tla)
for the transitions and `MeetingStreamSafety`. The extra bit records `durable`.

One valid session with matching IDs and well-formed payloads. Model readiness and audio persistence may arrive in either order. OS durability is a separate contract. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard modelReady, !recognitionFailed`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in append, finish in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
