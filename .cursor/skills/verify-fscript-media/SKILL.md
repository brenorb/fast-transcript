---
name: verify-fscript-media
description: "Verify media when changing Workspace.swift or start, cancel, finishOperation."
---

# Transcribe a file or link

Cancellation must win over a late successful exit. Otherwise a cancelled job becomes an exportable completed document.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py media --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[Workspace.swift](../../../desktop/Sources/FastTranscriptApp/Workspace.swift) · start, cancel, finishOperation.
The guarded decision is `if cancelRequested { self.status = "Cancelled · partial text retained"; return }`. See [Media.tla](Media.tla)
for the transitions and `MediaSafety`. The extra bit records `cancelled`.

One admitted job with a valid event stream, one cancellation while processing and one exit. This checks publication of the completed document, not deletion of CLI output. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false { self.status = "Cancelled · partial text retained"; return }`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in start, cancel, finishOperation in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
