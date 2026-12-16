---
name: verify-fscript-notes
description: "Verify notes when changing notes.rs or generate."
---

# Create notes from a transcript

An unsuccessful agent must not publish notes even if it wrote text. Partial output can be mistaken for a complete summary.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py notes --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[notes.rs](../../../src/notes.rs) · generate.
The guarded decision is `if !status.success() {`. See [Notes.tla](Notes.tla)
for the transitions and `NotesSafety`. The extra bit records `failed`.

One local agent child and one output path. A failing process can leave valid UTF-8 content. Prompt correctness and actual remote processing are excluded. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false {`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in generate in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
