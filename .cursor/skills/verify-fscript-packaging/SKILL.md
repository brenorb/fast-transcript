---
name: verify-fscript-packaging
description: "Verify packaging when changing package_macos_app.py or notarize."
---

# Notarize a Mac archive

A rejected receipt cannot authorize stapling. Otherwise packaging can continue with an unapproved build.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py packaging --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[package_macos_app.py](../../../scripts/package_macos_app.py) · notarize.
The guarded decision is `if receipt.get('status') != 'Accepted' or not receipt.get('id'):`. See [Packaging.tla](Packaging.tla)
for the transitions and `PackagingSafety`. The extra bit records `accepted`.

One completed submission with an ID, accepted or rejected. No network, signing or distribution side effects. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if not receipt.get('id'):`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in notarize in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
