---- MODULE Recognition ----
\* src/meetings/schedule.rs — advance, partition, recognize
\* One closing span, a successful recognition and a binary stability comparison. Verified silent audio is exempt. Cadence and partition selection are inputs.
CONSTANT GuardPresent
VARIABLES phase, tooEarly
vars == <<phase, tooEarly>>
Init == phase = "Span ready" /\ tooEarly = FALSE

Stable == /\ phase = "Span ready"
    /\ phase' = "Committed"
    /\ UNCHANGED tooEarly
Quiet == /\ phase = "Span ready"
    /\ phase' = "Committed"
    /\ UNCHANGED tooEarly
Ahead == /\ phase = "Span ready"
    /\ phase' = "Unstable speech"
    /\ tooEarly' = TRUE
Wait == /\ phase = "Unstable speech"
    /\ GuardPresent
    /\ phase' = "Draft retained"
    /\ UNCHANGED tooEarly
Early == /\ phase = "Unstable speech"
    /\ ~GuardPresent
    /\ phase' = "Committed"
    /\ UNCHANGED tooEarly
Done == phase \in {"Committed", "Draft retained"} /\ UNCHANGED vars

Next == Stable
     \/ Quiet
     \/ Ahead
     \/ Wait
     \/ Early
     \/ Done
RecognitionSafety == phase = "Committed" => ~tooEarly
====
