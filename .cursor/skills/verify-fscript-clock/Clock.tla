---- MODULE Clock ----
\* src/clocked_pcm.rs — observe, push
\* One existing clock and one next timestamp. A backward jump exceeds the gap threshold. Assume the independent drift check passes if reached. No numeric error bounds.
CONSTANT GuardPresent
VARIABLES phase, backwards
vars == <<phase, backwards>>
Init == phase = "Clock running" /\ backwards = FALSE

Back == /\ phase = "Clock running"
    /\ phase' = "Backward jump"
    /\ backwards' = TRUE
Gap == /\ phase = "Clock running"
    /\ phase' = "New segment"
    /\ UNCHANGED backwards
Normal == /\ phase = "Clock running"
    /\ phase' = "Packet accepted"
    /\ UNCHANGED backwards
Reject == /\ phase = "Backward jump"
    /\ GuardPresent
    /\ phase' = "Interrupted"
    /\ UNCHANGED backwards
Ignore == /\ phase = "Backward jump"
    /\ ~GuardPresent
    /\ phase' = "Packet accepted"
    /\ UNCHANGED backwards
Done == phase \in {"Interrupted", "New segment", "Packet accepted"} /\ UNCHANGED vars

Next == Back
     \/ Gap
     \/ Normal
     \/ Reject
     \/ Ignore
     \/ Done
ClockSafety == phase = "Packet accepted" => ~backwards
====
