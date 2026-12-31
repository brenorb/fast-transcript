---
name: verify-fscript-recorder
description: "Verify recorder when changing recording.rs or run_session, Active::start."
---

# Protect an active microphone clip

A second start cannot replace the active clip. Otherwise the first clip may be lost.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py recorder --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[recording.rs](../../../src/recording.rs) · run_session, Active::start.
The guarded decision is `Request::Start if active.is_none()`. See [Recorder.tla](Recorder.tla)
for the transitions and `RecorderSafety`. The extra bit records `busy`.

Control mode with one microphone, two commands and successful initial capture. A replacement attempt is observable before the device opens. Worker loading and audio quality are excluded. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `Request::Start if true`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in run_session, Active::start in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
