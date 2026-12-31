---
name: verify-fscript-live-reader
description: "Verify live-reader when changing TranscriptReader.swift or TranscriptScrollState.observe, Probe.movedUp, onPreferenceChange."
---

# Read earlier speech while recording

A queued follow must respect an upward gesture seen by the probe. Otherwise new words pull the reader away from earlier text.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py live-reader --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[TranscriptReader.swift](../../../desktop/Sources/FastTranscriptApp/TranscriptReader.swift) · TranscriptScrollState.observe, Probe.movedUp, onPreferenceChange.
The guarded decision is `if probe.movedUp(since: metrics) {`. See [LiveReader.tla](LiveReader.tla)
for the transitions and `LiveReaderSafety`. The extra bit records `moved`.

One queued follow and a detectable gesture before the next geometry sample. Assumes an attached probe, no competing queued work and a valid clip view. Saved documents use a different reader. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false {`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in TranscriptScrollState.observe, Probe.movedUp, onPreferenceChange in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
