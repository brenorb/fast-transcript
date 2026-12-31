---- MODULE Shortcut ----
\* src/shortcut.rs — HoldState::push
\* One down edge, one auto-repeat and a release with queue capacity available. OS registration and overflow are excluded.
CONSTANT GuardPresent
VARIABLES phase, repeated
vars == <<phase, repeated>>
Init == phase = "Key up" /\ repeated = FALSE

Down == /\ phase = "Key up"
    /\ phase' = "Press queued"
    /\ UNCHANGED repeated
Repeat == /\ phase = "Press queued"
    /\ phase' = "Key held"
    /\ repeated' = TRUE
Filter == /\ phase = "Key held"
    /\ GuardPresent
    /\ phase' = "Waiting for release"
    /\ UNCHANGED repeated
Duplicate == /\ phase = "Key held"
    /\ ~GuardPresent
    /\ phase' = "Press queued"
    /\ UNCHANGED repeated
Up == /\ phase = "Waiting for release"
    /\ phase' = "Released"
    /\ UNCHANGED repeated
Done == phase \in {"Released"} /\ UNCHANGED vars

Next == Down
     \/ Repeat
     \/ Filter
     \/ Duplicate
     \/ Up
     \/ Done
ShortcutSafety == phase = "Press queued" => ~repeated
====
