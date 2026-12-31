---
name: verify-fscript-paste
description: "Verify paste when changing DictationPaste.swift or beginClip, deliver, paste."
---

# Paste into the original app

Only the copied revision may pass the final paste check. Otherwise a different clipboard item can be pasted into the meeting chat.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py paste --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[DictationPaste.swift](../../../desktop/Sources/FastTranscriptApp/DictationPaste.swift) · beginClip, deliver, paste.
The guarded decision is `board.changeCount == revision`. See [Paste.tla](Paste.tla)
for the transitions and `PasteSafety`. The model tracks clipboard replacement, focus, permission and held modifiers.

One captured target and one clipboard replacement before the final guard. Target validity, permission and modifier release are sampled. The OS race after validation and actual insertion are outside this check. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `true`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in beginClip, deliver, paste in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
