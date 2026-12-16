---
name: verify-fscript-storage
description: "Verify storage when changing meeting_store.rs or Writer::checkpoint, Writer::finish."
---

# Close a durable recording

A stopped manifest requires a successful checkpoint. Otherwise the app may treat incomplete audio as safely closed.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py storage --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[meeting_store.rs](../../../src/meeting_store.rs) · Writer::checkpoint, Writer::finish.
The guarded decision is `self.checkpoint()?;
        self.manifest.state = State::Stopped;`. See [Storage.tla](Storage.tla)
for the transitions and `StorageSafety`. The extra bit records `checkpointed`.

One writer with exclusive ownership. Checkpoint success includes syncing two tracks and their manifest. A later manifest write can succeed after a transient error. No filesystem crash guarantees. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `let _ = self.checkpoint();
        self.manifest.state = State::Stopped;`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in Writer::checkpoint, Writer::finish in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
