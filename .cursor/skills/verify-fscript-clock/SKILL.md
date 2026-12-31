---
name: verify-fscript-clock
description: "Verify clock when changing clocked_pcm.rs or observe, push."
---

# Align device time

A large backward time jump must interrupt capture. Overlapping clock epochs can corrupt timing.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py clock --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[clocked_pcm.rs](../../../src/clocked_pcm.rs) · observe, push.
The guarded decision is `if jump < -GAP_SECONDS`. See [Clock.tla](Clock.tla)
for the transitions and `ClockSafety`. The extra bit records `backwards`.

One existing clock and one next timestamp. A backward jump exceeds the gap threshold. Assume the independent drift check passes if reached. No numeric error bounds. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in observe, push in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
