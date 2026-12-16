---
name: verify-fscript-media-range
description: "Verify media-range when changing media_range.rs or parse, resolve."
---

# Select part of a recording

A trailing duration must not combine with explicit bounds. Otherwise users can transcribe a different interval from the one they intended.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py media-range --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[media_range.rs](../../../src/media_range.rs) · parse, resolve.
The guarded decision is `if last.is_some() && (start.is_some() || end.is_some())`. See [MediaRange.tla](MediaRange.tla)
for the transitions and `MediaRangeSafety`. The extra bit records `mixed`.

One valid positive duration and optional explicit start. Number parsing, out-of-bounds errors and caption clipping are separate. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in parse, resolve in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
