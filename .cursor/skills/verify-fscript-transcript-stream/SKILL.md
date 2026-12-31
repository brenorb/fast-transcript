---
name: verify-fscript-transcript-stream
description: "Verify transcript-stream when changing TranscriptStream.swift or append, finish."
---

# Keep media jobs separate

An update from another job cannot replace this transcript. Mixing jobs can silently corrupt exported text.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py transcript-stream --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[TranscriptStream.swift](../../../desktop/Sources/FastTranscriptClient/TranscriptStream.swift) · append, finish.
The guarded decision is `guard event.job_id == jobID else`. See [TranscriptStream.tla](TranscriptStream.tla)
for the transitions and `TranscriptStreamSafety`. The extra bit records `otherJob`.

Two job IDs and one update with valid envelope and sequence. JSON decoding, chunk boundaries and job exit are separate. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `guard true else`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in append, finish in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
