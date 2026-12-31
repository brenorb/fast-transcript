---
name: verify-fscript-recovery
description: "Verify recovery when changing meeting_store.rs or recover, recover_locked."
---

# Recover an interrupted meeting

Recovery must not rewrite a closed recording. Unnecessary repairs can alter saved audio and interruption status.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py recovery --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[meeting_store.rs](../../../src/meeting_store.rs) · recover, recover_locked.
The guarded decision is `if manifest.state != State::Recording`. See [Recovery.tla](Recovery.tla)
for the transitions and `RecoverySafety`. The extra bit records `closed`.

A locked directory and one valid manifest. Track metadata is readable. Audio repair details and file failures are outside this gate. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in recover, recover_locked in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
