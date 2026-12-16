---
name: verify-fscript-workspace
description: "Verify workspace when changing Workspace.swift or dictationCompleted."
---

# Keep dictation separate from a meeting

A late clip must not be delivered during an active meeting. Otherwise it may overwrite the clipboard while the user records.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py workspace --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[Workspace.swift](../../../desktop/Sources/FastTranscriptApp/Workspace.swift) · dictationCompleted.
The guarded decision is `operation == nil, !meeting.isActive, !shuttingDown`. See [Workspace.tla](Workspace.tla)
for the transitions and `WorkspaceSafety`. The extra bit records `meetingActive`.

One nonempty result, no ordinary job and no shutdown. The late callback is injected at the handler boundary. Normal admission may prevent this overlap. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `operation == nil, !shuttingDown`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in dictationCompleted in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
