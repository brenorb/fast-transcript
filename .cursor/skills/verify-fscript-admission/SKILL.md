---
name: verify-fscript-admission
description: "Verify admission when changing AutomaticMeetingController.swift or start, suppress, stopWatching."
---

# Stop automatic recording during admission

A pending stop must block acceptance after reservation. An obsolete reply could start unwanted recording.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py admission --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[AutomaticMeetingController.swift](../../../desktop/Sources/FastTranscriptApp/AutomaticMeetingController.swift) · start, suppress, stopWatching.
The guarded decision is `if reserved && !requestedStop && pendingSuppressions == 0`. See [Admission.tla](Admission.tla)
for the transitions and `AdmissionSafety`. The extra bit records `stopPending`.

One watcher generation, one offer, no pending suppression and one suspension while reserving the workspace. The check ends at dispatch, before pipe delivery. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if reserved && pendingSuppressions == 0`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in start, suppress, stopWatching in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
