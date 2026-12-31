---
name: verify-fscript-startup
description: "Verify startup when changing SingleApplication.swift or ApplicationStartup.resolve, wait."
---

# Resolve app startup once

A secondary startup decision must stay secondary. Changing it can give different windows conflicting ownership.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py startup --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[SingleApplication.swift](../../../desktop/Sources/FastTranscriptApp/SingleApplication.swift) · ApplicationStartup.resolve, wait.
The guarded decision is `guard decision == nil else { return }`. See [Startup.tla](Startup.tla)
for the transitions and `StartupSafety`. The extra bit records `secondary`.

One startup object and two competing resolve calls. OS file locks, peer election and application termination are external. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard true else { return }`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in ApplicationStartup.resolve, wait in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
