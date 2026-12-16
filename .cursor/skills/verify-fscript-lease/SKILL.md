---
name: verify-fscript-lease
description: "Verify lease when changing SingleApplication.swift or ApplicationLease.acquire, deinit."
---

# Launch a single desktop owner

Two instances must not both obtain the desktop lease. Otherwise two helpers may respond to a single shortcut.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py lease --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[SingleApplication.swift](../../../desktop/Sources/FastTranscriptApp/SingleApplication.swift) · ApplicationLease.acquire, deinit.
The guarded decision is `guard flock(descriptor, LOCK_EX | LOCK_NB) == 0`. See [Lease.tla](Lease.tla)
for the transitions and `LeaseSafety`. The extra bit records `occupied`.

Two app processes opening the same regular file and a functioning Unix lock. No unlink, process crashes or CLI jobs. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard true`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in ApplicationLease.acquire, deinit in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
