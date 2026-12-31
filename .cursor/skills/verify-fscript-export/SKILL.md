---
name: verify-fscript-export
description: "Verify export when changing Workspace.swift or export."
---

# Export a saved document

Starting another job while the panel is open must prevent export at the final check. Overlapping jobs can overwrite workspace status.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py export --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[Workspace.swift](../../../desktop/Sources/FastTranscriptApp/Workspace.swift) · export.
The guarded decision is `guard !self.busy else { return }`. See [Export.tla](Export.tla)
for the transitions and `ExportSafety`. The extra bit records `becameBusy`.

One save panel and one competing job before the main actor callback. Job remains active until the decision. The destination write is covered by delivery. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard true else { return }`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in export in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
