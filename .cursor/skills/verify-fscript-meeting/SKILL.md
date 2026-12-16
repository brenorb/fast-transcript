---
name: verify-fscript-meeting
description: "Verify meeting when changing MeetingController.swift or start, stop, present, finishSuccessful."
---

# Start and stop a meeting

A stop before readiness must prevent the start command. Ignoring it opens capture after the user stopped.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py meeting --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[MeetingController.swift](../../../desktop/Sources/FastTranscriptApp/MeetingController.swift) · start, stop, present, finishSuccessful.
The guarded decision is `if stopRequested || cancelRequested { process.cancel() }`. See [Meeting.tla](Meeting.tla)
for the transitions and `MeetingSafety`. The extra bit records `stoppedEarly`.

One live session through a normal completion or an early stop. The model checks sending start, not capture hardware, errors after start or replay. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if cancelRequested { process.cancel() }`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in start, stop, present, finishSuccessful in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
