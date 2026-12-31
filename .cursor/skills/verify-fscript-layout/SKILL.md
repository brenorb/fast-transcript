---
name: verify-fscript-layout
description: "Verify layout when changing Workspace.swift or meetingEvent, flushMeetingLayout."
---

# Coalesce live paragraph changes

A second reflow cannot create another timer while a layout is pending. Competing timers can flush revisions at unexpected times.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py layout --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[Workspace.swift](../../../desktop/Sources/FastTranscriptApp/Workspace.swift) · meetingEvent, flushMeetingLayout.
The guarded decision is `if layoutTask == nil {`. See [Layout.tla](Layout.tla)
for the transitions and `LayoutSafety`. The extra bit records `queued`.

Two consecutive reflows before the 400 ms deadline, one pending snapshot and a possible completion. Elapsed wall time and pixel placement are excluded. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if true {`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in meetingEvent, flushMeetingLayout in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
