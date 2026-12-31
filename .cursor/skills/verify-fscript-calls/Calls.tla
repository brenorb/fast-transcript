---- MODULE Calls ----
\* src/calls.rs — update
\* One supported app and two elapsed-time classes below and at confirmation. A gap or incomplete sample clears the candidate. End debounce is separate.
CONSTANT GuardPresent
VARIABLES phase, confirmed
vars == <<phase, confirmed>>
Init == phase = "Quiet" /\ confirmed = FALSE

Detect == /\ phase = "Quiet"
    /\ phase' = "Candidate"
    /\ UNCHANGED confirmed
Gap == /\ phase = "Candidate"
    /\ phase' = "Quiet"
    /\ UNCHANGED confirmed
Short == /\ phase = "Candidate"
    /\ GuardPresent
    /\ phase' = "Candidate"
    /\ UNCHANGED confirmed
Premature == /\ phase = "Candidate"
    /\ ~GuardPresent
    /\ phase' = "Call active"
    /\ UNCHANGED confirmed
Confirm == /\ phase = "Candidate"
    /\ phase' = "Call active"
    /\ confirmed' = TRUE
Done == phase \in {"Call active"} /\ UNCHANGED vars

Next == Detect
     \/ Gap
     \/ Short
     \/ Premature
     \/ Confirm
     \/ Done
CallsSafety == phase = "Call active" => confirmed
====
