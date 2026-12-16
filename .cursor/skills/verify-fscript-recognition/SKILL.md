---
name: verify-fscript-recognition
description: "Verify recognition when changing schedule.rs or advance, partition, recognize."
---

# Commit speech only behind the stable boundary

Non-silent spans cannot commit ahead of stable audio. Early commitment can freeze the wrong words.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py recognition --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[schedule.rs](../../../src/meetings/schedule.rs) · advance, partition, recognize.
The guarded decision is `if span.core_end_frame > stable && !silence`. See [Recognition.tla](Recognition.tla)
for the transitions and `RecognitionSafety`. The extra bit records `tooEarly`.

One closing span, a successful recognition and a binary stability comparison. Verified silent audio is exempt. Cadence and partition selection are inputs. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false && !silence`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in advance, partition, recognize in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
