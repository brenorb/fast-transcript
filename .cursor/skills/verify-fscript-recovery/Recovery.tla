---- MODULE Recovery ----
\* src/meeting_store.rs — recover, recover_locked
\* A locked directory and one valid manifest. Track metadata is readable. Audio repair details and file failures are outside this gate.
CONSTANT GuardPresent
VARIABLES phase, closed
vars == <<phase, closed>>
Init == phase = "Inspecting" /\ closed = FALSE

Stopped == /\ phase = "Inspecting"
    /\ phase' = "Already stopped"
    /\ closed' = TRUE
Interrupted == /\ phase = "Inspecting"
    /\ phase' = "Already interrupted"
    /\ closed' = TRUE
Abandoned == /\ phase = "Inspecting"
    /\ phase' = "Repair tracks"
    /\ UNCHANGED closed
Leave == /\ phase = "Already stopped"
    /\ GuardPresent
    /\ phase' = "Preserved"
    /\ UNCHANGED closed
Skip == /\ phase = "Already interrupted"
    /\ GuardPresent
    /\ phase' = "Preserved"
    /\ UNCHANGED closed
Rewrite == /\ phase = "Already stopped"
    /\ ~GuardPresent
    /\ phase' = "Repair tracks"
    /\ UNCHANGED closed
Repeat == /\ phase = "Already interrupted"
    /\ ~GuardPresent
    /\ phase' = "Repair tracks"
    /\ UNCHANGED closed
Save == /\ phase = "Repair tracks"
    /\ phase' = "Recovered as interrupted"
    /\ UNCHANGED closed
Done == phase \in {"Preserved", "Recovered as interrupted"} /\ UNCHANGED vars

Next == Stopped
     \/ Interrupted
     \/ Abandoned
     \/ Leave
     \/ Skip
     \/ Rewrite
     \/ Repeat
     \/ Save
     \/ Done
RecoverySafety == phase = "Repair tracks" => ~closed
====
