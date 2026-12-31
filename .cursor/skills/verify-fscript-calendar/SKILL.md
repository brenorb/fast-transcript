---
name: verify-fscript-calendar
description: "Verify calendar when changing calendar.rs or recording_context."
---

# Use calendar names with permission

Disabling calendar naming must prevent an automatic calendar read. An unwanted query exposes event information.

Run from the repository root with Python 3.11+, Java 21 and TLA+ tools 1.7.4
(TLC 2.19). Set JAVA to the Java executable and TLA2TOOLS to the absolute JAR path.

```sh
python3 scripts/check-flows.py calendar --mutate
```

## Coverage and limits

Reviewed at `69098265068bafbde6dabc16bce1eb6a9f590917`.
[calendar.rs](../../../src/calendar.rs) · recording_context.
The guarded decision is `if !Preferences::load()?.name_meetings`. See [Calendar.tla](Calendar.tla)
for the transitions and `CalendarSafety`. The extra bit records `optedIn`.

One automatic recording context lookup, valid window and one permission sample. Explicit list and match commands are independent. Externally supplied outcomes are nondeterministic. This checks safety
over reachable model states. It does not prove progress, timing or API behavior.

Read every result with pstack /statechart using the adjacent config and view.
The scratch fault changes the decision to `if false`. The checker recognizes
that exact edit and switches the model guard off. It does not compile the source
or infer other semantics. Unknown source changes require review.

Replay a failure in recording_context in trace order. Check each precondition and
interleaving against the implementation. Report a reachable violation before
changing the model. For drift, update actions, binding and negative test together,
check the normal and broken cases again and only then advance the reviewed commit
and SHA-256 in source.json. Use /maintain-formal-verification-skill for missed edits.
