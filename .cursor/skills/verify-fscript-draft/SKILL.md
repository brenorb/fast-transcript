---
name: verify-fscript-draft
description: "Verify draft when changing LiveMeetingDraft.swift or update, styled."
---

# Stabilize live words

Reformatting alone cannot confirm a gray word. Otherwise an unconfirmed word appears final.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py draft --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[LiveMeetingDraft.swift](../../../desktop/Sources/FastTranscriptApp/LiveMeetingDraft.swift) · update, styled.
The guarded decision is `let stable = advanced ? agreement`. See [Draft.tla](Draft.tla)
for the transitions and `DraftSafety`. The extra bit records `advanced`.

One provisional word above a fixed boundary and an identical or revised next hypothesis. Speaker colors and the full multiword suffix are abstracted. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `let stable = true ? agreement`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in update, styled in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
