---
name: verify-fscript-supervisor
description: "Verify supervisor when changing job.rs or run, Worker::terminate."
---

# Stop a supervised recording

The first interrupt must allow a recording to finish. Immediate termination risks losing the final transcript.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py supervisor --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[job.rs](../../../src/job.rs) · run, Worker::terminate.
The guarded decision is `interrupts > usize::from(finish_on_interrupt)`. See [Supervisor.tla](Supervisor.tla)
for the transitions and `SupervisorSafety`. The extra bit records `second`.

Unix worker with finish on interrupt enabled, no external cancellation and up to two distinct interrupt observations. Signal delivery and worker cleanup are omitted. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `interrupts >= usize::from(finish_on_interrupt)`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in run, Worker::terminate in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
