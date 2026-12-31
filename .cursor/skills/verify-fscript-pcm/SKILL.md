---
name: verify-fscript-pcm
description: "Verify pcm when changing pcm_stream.rs or push, finish."
---

# Finish a fragmented audio stream

An unmatched byte cannot end a signed 16-bit sample stream successfully. Otherwise truncated audio appears complete.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py pcm --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[pcm_stream.rs](../../../src/pcm_stream.rs) · push, finish.
The guarded decision is `if self.pending.is_some() {`. See [Pcm.tla](Pcm.tla)
for the transitions and `PcmSafety`. The extra bit records `odd`.

One pair of bytes split across two reads, with optional early EOF. This is parity only and excludes sample values and recognition. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false {`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in push, finish in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
