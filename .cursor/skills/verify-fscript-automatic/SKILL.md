---
name: verify-fscript-automatic
description: "Verify automatic when changing meeting_watch.rs or Policy::observe, offered, accept, suppress."
---

# Accept a call once

An accepted continuous episode cannot be offered again. Duplicate offers can restart a stopped recording.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py automatic --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[meeting_watch.rs](../../../src/meeting_watch.rs) · Policy::observe, offered, accept, suppress.
The guarded decision is `self.active && !self.consumed && !self.suppressed`. See [Automatic.tla](Automatic.tla)
for the transitions and `AutomaticSafety`. The extra bit records `accepted`.

Unbounded repetition over one current episode with four Boolean flags. Absence with input still present preserves suppression. IDs, detector debouncing and subprocess behavior are external. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `self.active && !self.suppressed`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in Policy::observe, offered, accept, suppress in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
