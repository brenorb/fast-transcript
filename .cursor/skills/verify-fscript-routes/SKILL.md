---
name: verify-fscript-routes
description: "Verify routes when changing meeting_store.rs or route_interrupted, try_resume_route, resolve_route."
---

# Recover a meeting audio device

Reconnection needs new recorded frames. A device that only repeats the last frame must not close an audio gap.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py routes --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[meeting_store.rs](../../../src/meeting_store.rs) · route_interrupted, try_resume_route, resolve_route.
The guarded decision is `self.frames(interruption.track) <= interruption.last_audio_end_frame.max(first)`. See [Routes.tla](Routes.tla)
for the transitions and `RoutesSafety`. The extra bit records `fresh`.

One track and one interrupted route. Compare the latest position with the larger of the two frame boundaries. Assume successful checkpoints. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `self.frames(interruption.track) < interruption.last_audio_end_frame.max(first)`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in route_interrupted, try_resume_route, resolve_route in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
