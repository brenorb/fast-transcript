---- MODULE MediaRange ----
\* src/media_range.rs — parse, resolve
\* One valid positive duration and optional explicit start. Number parsing, out-of-bounds errors and caption clipping are separate.
CONSTANT GuardPresent
VARIABLES phase, mixed
vars == <<phase, mixed>>
Init == phase = "Choose interval" /\ mixed = FALSE

Bounds == /\ phase = "Choose interval"
    /\ phase' = "Selection parsed"
    /\ UNCHANGED mixed
Last == /\ phase = "Choose interval"
    /\ phase' = "Selection parsed"
    /\ UNCHANGED mixed
Mix == /\ phase = "Choose interval"
    /\ phase' = "Conflicting fields"
    /\ mixed' = TRUE
Reject == /\ phase = "Conflicting fields"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED mixed
Ignore == /\ phase = "Conflicting fields"
    /\ ~GuardPresent
    /\ phase' = "Selection parsed"
    /\ UNCHANGED mixed
Resolve == /\ phase = "Selection parsed"
    /\ phase' = "Interval ready"
    /\ UNCHANGED mixed
Done == phase \in {"Interval ready", "Rejected"} /\ UNCHANGED vars

Next == Bounds
     \/ Last
     \/ Mix
     \/ Reject
     \/ Ignore
     \/ Resolve
     \/ Done
MediaRangeSafety == phase = "Selection parsed" => ~mixed
====
