---
name: verify-fscript-attribution
description: "Verify attribution when changing attribution.rs or regions."
---

# Avoid assigning overlapping voices

Two distinct active speakers must not get one confident label. A false label misattributes speech.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py attribution --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[attribution.rs](../../../src/meetings/attribution.rs) · regions.
The guarded decision is `(active.len() == 1).then`. See [Attribution.tla](Attribution.tla)
for the transitions and `AttributionSafety`. The extra bit records `overlap`.

One elementary audio interval with zero, one or two distinct identities. Excludes boundary rounding and later stitching of silent gaps. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `(active.len() >= 1).then`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in regions in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
