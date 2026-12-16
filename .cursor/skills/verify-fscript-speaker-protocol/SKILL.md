---
name: verify-fscript-speaker-protocol
description: "Verify speaker-protocol when changing Protocol.swift or AudioTimeline.accept."
---

# Close the speaker analysis stream

The helper must reject audio after finish. Late samples would change the meaning of published speaker turns.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py speaker-protocol --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[Protocol.swift](../../../speakers/Sources/SpeakerProtocol/Protocol.swift) · AudioTimeline.accept.
The guarded decision is `guard !finished else`. See [SpeakerProtocol.tla](SpeakerProtocol.tla)
for the transitions and `SpeakerProtocolSafety`. The extra bit records `finished`.

One finish request and one valid contiguous audio packet on either side. Model inference and serialization limits are outside scope. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard true else`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in AudioTimeline.accept in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
