---
name: verify-fscript-saved-reader
description: "Verify saved-reader when changing SearchableDocument.swift or DocumentFind.perform, DocumentScrollView.layout."
---

# Search a saved transcript

Find must not take focus from an attached sheet. Otherwise typing while exporting may go to the reader.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py saved-reader --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[SearchableDocument.swift](../../../desktop/Sources/FastTranscriptApp/SearchableDocument.swift) · DocumentFind.perform, DocumentScrollView.layout.
The guarded decision is `window.isKeyWindow, window.attachedSheet == nil`. See [SavedReader.tla](SavedReader.tla)
for the transitions and `SavedReaderSafety`. The extra bit records `sheet`.

One key window with a mounted, available reader. Tests cover scrolling separately. TextKit geometry, search results and event routing after dispatch are excluded. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `window.isKeyWindow`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in DocumentFind.perform, DocumentScrollView.layout in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
