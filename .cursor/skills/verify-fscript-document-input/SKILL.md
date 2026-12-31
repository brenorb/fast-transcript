---
name: verify-fscript-document-input
description: "Verify document-input when changing notes_input.rs or unwrap_completed."
---

# Read a completed transcript for notes

An update envelope cannot be used as a completed result. Otherwise partial words may be summarized as final.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py document-input --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[notes_input.rs](../../../src/notes_input.rs) · unwrap_completed.
The guarded decision is `value["version"] != 1 || value["type"] != "completed"`. See [DocumentInput.tla](DocumentInput.tla)
for the transitions and `DocumentInputSafety`. The extra bit records `partial`.

One version-one event with a result-shaped payload. Native documents, plain text and JSON syntax errors are excluded. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `value["version"] != 1`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in unwrap_completed in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
