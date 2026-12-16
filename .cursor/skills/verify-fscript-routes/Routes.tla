---- MODULE Routes ----
\* src/meeting_store.rs — route_interrupted, try_resume_route, resolve_route
\* One track and one interrupted route. Compare the latest position with the larger of the two frame boundaries. Assume successful checkpoints.
CONSTANT GuardPresent
VARIABLES phase, fresh
vars == <<phase, fresh>>
Init == phase = "Recording" /\ fresh = FALSE

Disconnect == /\ phase = "Recording"
    /\ phase' = "Gap noted"
    /\ UNCHANGED fresh
Return == /\ phase = "Gap noted"
    /\ phase' = "Boundary only"
    /\ UNCHANGED fresh
Poll == /\ phase = "Boundary only"
    /\ GuardPresent
    /\ phase' = "Boundary only"
    /\ UNCHANGED fresh
Premature == /\ phase = "Boundary only"
    /\ ~GuardPresent
    /\ phase' = "Reconnected"
    /\ UNCHANGED fresh
Append == /\ phase = "Boundary only"
    /\ phase' = "New audio"
    /\ fresh' = TRUE
Resume == /\ phase = "New audio"
    /\ phase' = "Reconnected"
    /\ UNCHANGED fresh
Done == phase \in {"Reconnected"} /\ UNCHANGED vars

Next == Disconnect
     \/ Return
     \/ Poll
     \/ Premature
     \/ Append
     \/ Resume
     \/ Done
RoutesSafety == phase = "Reconnected" => fresh
====
