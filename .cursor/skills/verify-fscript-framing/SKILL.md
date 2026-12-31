---
name: verify-fscript-framing
description: "Verify framing when changing JSONLines.swift or append, finish."
---

# Detect a truncated event

A stream cannot finish with an incomplete event. Otherwise a lost final update could look like success.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py framing --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[JSONLines.swift](../../../desktop/Sources/FastTranscriptClient/JSONLines.swift) · append, finish.
The guarded decision is `guard pending.allSatisfy({ [UInt8(9), 10, 13, 32].contains($0) })`. See [Framing.tla](Framing.tla)
for the transitions and `FramingSafety`. The extra bit records `partial`.

One nonblank line and its optional newline. Whitespace-only suffixes, decoding and event validation are independent. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard true`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in append, finish in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
