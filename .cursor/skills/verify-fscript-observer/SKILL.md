---
name: verify-fscript-observer
description: "Verify observer when changing meeting_observer.py or MeetingObserver.consume."
---

# Replay meeting edits once

An already observed sequence must not be replayed. A duplicate insert can falsify benchmark results.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py observer --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[meeting_observer.py](../../../scripts/meeting_observer.py) · MeetingObserver.consume.
The guarded decision is `if event['sequence'] <= self.sequence:`. See [Observer.tla](Observer.tla)
for the transitions and `ObserverSafety`. The extra bit records `repeat`.

Two deliveries of the same update. The invariant concerns attempting to apply the edit before revision validation. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if event['sequence'] < self.sequence:`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in MeetingObserver.consume in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
