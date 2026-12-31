---
name: verify-fscript-capture
description: "Verify capture when changing meeting_capture.rs or Stop::request, Stop::frames."
---

# Share a single recording cutoff

The first successful stop request fixes both track cutoffs. Replacing it could give the microphone and system track different lengths.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py capture --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[meeting_capture.rs](../../../src/meeting_capture.rs) · Stop::request, Stop::frames.
The guarded decision is `.compare_exchange(u64::MAX, elapsed, Ordering::SeqCst, Ordering::SeqCst);`. See [Capture.tla](Capture.tla)
for the transitions and `CaptureSafety`. The first atomic write is remembered independently of the two track reads.

Two stop requests and two independent track reads. Times are represented by two distinct elapsed values. No resampling or filesystem guarantees. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `.swap(elapsed, Ordering::SeqCst);`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in Stop::request, Stop::frames in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
