---
name: verify-fscript-calls
description: "Verify calls when changing calls.rs or update."
---

# Confirm a call before offering it

A new call requires sustained input and output. A transient audio request can otherwise trigger recording.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py calls --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[calls.rs](../../../src/calls.rs) · update.
The guarded decision is `if now - *since >= CONFIRM_MS`. See [Calls.tla](Calls.tla)
for the transitions and `CallsSafety`. The extra bit records `confirmed`.

One supported app and two elapsed-time classes below and at confirmation. A gap or incomplete sample clears the candidate. End debounce is separate. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if now - *since >= 0`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in update in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
