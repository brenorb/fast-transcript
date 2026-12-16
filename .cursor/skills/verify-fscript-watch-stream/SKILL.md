---
name: verify-fscript-watch-stream
description: "Verify watch-stream when changing MeetingWatchStream.swift or append, finish."
---

# Prevent overlapping automatic sessions

A second accepted episode must not replace an unfinished meeting decoder. That would orphan the first transcript.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py watch-stream --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[MeetingWatchStream.swift](../../../desktop/Sources/FastTranscriptClient/MeetingWatchStream.swift) · append, finish.
The guarded decision is `guard meeting == nil, let value = event.data.episode`. See [WatchStream.tla](WatchStream.tla)
for the transitions and `WatchStreamSafety`. The extra bit records `overlap`.

Two valid episode numbers and a ready watcher. The second acceptance arrives before session exit. Inner event validation is separate. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard let value = event.data.episode`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in append, finish in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
