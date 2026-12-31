---
name: verify-fscript-timeline
description: "Verify timeline when changing timeline.rs or Record::revise_after, apply."
---

# Keep committed recognition intact

Speaker revisions must preserve committed words. Changing them silently alters previously settled speech.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py timeline --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[timeline.rs](../../../src/transcript/timeline.rs) · Record::revise_after, apply.
The guarded decision is `&& (words_changed || self.state != RecordState::Committed)`. See [Timeline.tla](Timeline.tla)
for the transitions and `TimelineSafety`. The extra bit records `rewritten`.

One stable record ID, fixed audio bounds and one later committed revision. Revision counters fit. This excludes speaker accuracy and draft deletion. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `&& self.state != RecordState::Committed`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in Record::revise_after, apply in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
