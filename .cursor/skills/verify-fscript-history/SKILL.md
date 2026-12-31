---
name: verify-fscript-history
description: "Verify history when changing MeetingHistory.swift or load, latestWithSpeech."
---

# Open the last meeting with speech

A blank transcript must not displace the last readable meeting. Otherwise Open last meeting opens an empty document.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py history --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[MeetingHistory.swift](../../../desktop/Sources/FastTranscriptApp/MeetingHistory.swift) · load, latestWithSpeech.
The guarded decision is `!snapshot.readingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty`. See [History.tla](History.tla)
for the transitions and `HistorySafety`. The extra bit records `blank`.

Two ordered candidates. The older one is readable or absent. Empty includes whitespace. File changes after enumeration and the separate History recovery UI are excluded. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `true`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in load, latestWithSpeech in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
