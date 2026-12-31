---
name: verify-fscript-process
description: "Verify process when changing CLIProcess.swift or claim, launched, cancel, exited."
---

# Cancel while the helper launches

A cancellation before PID registration must still request termination. Otherwise a helper can continue processing after cancellation.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py process --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[CLIProcess.swift](../../../desktop/Sources/FastTranscriptClient/CLIProcess.swift) · claim, launched, cancel, exited.
The guarded decision is `if cancelled { kill(pid, SIGTERM) }`. See [Process.tla](Process.tla)
for the transitions and `ProcessSafety`. The extra bit records `cancelled`.

One process and one cancel, with launch succeeding. Each locked decision is one step. Signal delivery, PID reuse and reaping are outside the bound. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false { kill(pid, SIGTERM) }`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in claim, launched, cancel, exited in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
