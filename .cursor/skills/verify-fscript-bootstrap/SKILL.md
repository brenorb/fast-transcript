---
name: verify-fscript-bootstrap
description: "Verify bootstrap when changing Workspace.swift or bootstrap, start."
---

# Open media while the app starts

Pending media must wait for a usable installation. A failed bootstrap must not dispatch a job against missing tools.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py bootstrap --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[Workspace.swift](../../../desktop/Sources/FastTranscriptApp/Workspace.swift) · bootstrap, start.
The guarded decision is `if let pendingInput, installation != nil`. See [Bootstrap.tla](Bootstrap.tla)
for the transitions and `BootstrapSafety`. The extra bit records `failed`.

One pending URL during startup, one bootstrap attempt, successful or failed. The check ends at scheduling, before the yielding task runs. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if let pendingInput`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in bootstrap, start in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
