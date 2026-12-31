---
name: verify-fscript-dictation
description: "Verify dictation when changing DictationController.swift or begin, end, receive, startClip, stopClip."
---

# Hold to dictate

Releasing during preparation must not start a clip later. A late start can record unintended speech.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py dictation --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[DictationController.swift](../../../desktop/Sources/FastTranscriptApp/DictationController.swift) · begin, end, receive, startClip, stopClip.
The guarded decision is `if trigger != nil { startClip() }`. See [Dictation.tla](Dictation.tla)
for the transitions and `DictationSafety`. The extra bit records `releasedCold`.

One shortcut press, one worker and one release. Permission and startup can fail. Toggle, retries and clipboard delivery are separate. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if true { startClip() }`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in begin, end, receive, startClip, stopClip in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
