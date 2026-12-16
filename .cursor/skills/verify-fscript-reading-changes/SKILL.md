---
name: verify-fscript-reading-changes
description: "Verify reading-changes when changing ReadingChanges.swift or ReadingState.apply, applying."
---

# Apply a live transcript update

A splice must target the displayed revision. Applying stale offsets can replace unrelated text.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py reading-changes --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[ReadingChanges.swift](../../../desktop/Sources/FastTranscriptClient/ReadingChanges.swift) · ReadingState.apply, applying.
The guarded decision is `changes.base_revision == revision`. See [ReadingChanges.tla](ReadingChanges.tla)
for the transitions and `ReadingChangesSafety`. The extra bit records `stale`.

One accepted revision and one later well-formed splice with a higher result revision. Offsets fit both snapshots. No transport failures. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `true`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in ReadingState.apply, applying in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
