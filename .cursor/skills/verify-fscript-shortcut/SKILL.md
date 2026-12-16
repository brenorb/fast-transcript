---
name: verify-fscript-shortcut
description: "Verify shortcut when changing shortcut.rs or HoldState::push."
---

# Filter repeated shortcut events

Holding a key must not enqueue another press. Duplicate edges can start extra clips.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py shortcut --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[shortcut.rs](../../../src/shortcut.rs) · HoldState::push.
The guarded decision is `if self.held == held {`. See [Shortcut.tla](Shortcut.tla)
for the transitions and `ShortcutSafety`. The extra bit records `repeated`.

One down edge, one auto-repeat and a release with queue capacity available. OS registration and overflow are excluded. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false {`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in HoldState::push in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
