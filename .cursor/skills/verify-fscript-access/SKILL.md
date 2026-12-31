---
name: verify-fscript-access
description: "Verify access when changing clipboard.rs or resolve_access."
---

# Check Accessibility without prompting

A passive permission check must not open a prompt. Repeated prompts interrupt dictation.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py access --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[clipboard.rs](../../../src/clipboard.rs) · resolve_access.
The guarded decision is `if granted || !request {`. See [Access.tla](Access.tla)
for the transitions and `AccessSafety`. The extra bit records `explicit`.

One CLI inspection and an optional explicit request. The second permission sample may differ. The desktop preference is a separate client. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if granted {`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in resolve_access in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
