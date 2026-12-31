---
name: verify-fscript-speaker-worker
description: "Verify speaker-worker when changing speakers.rs or advance, confirmation."
---

# Associate speaker replies with audio

The speaker cursor must match the pending request. A stale response can assign voices to the wrong span.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py speaker-worker --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[speakers.rs](../../../src/meetings/speakers.rs) · advance, confirmation.
The guarded decision is `if reply.processed_frames != Some(expected)`. See [SpeakerWorker.tla](SpeakerWorker.tla)
for the transitions and `SpeakerWorkerSafety`. The extra bit records `mismatch`.

One ready helper and one pending nonterminal request. Other checks including the confirmation cursor and turn bounds pass. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in advance, confirmation in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
