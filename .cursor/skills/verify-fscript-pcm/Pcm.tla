---- MODULE Pcm ----
\* src/pcm_stream.rs — push, finish
\* One pair of bytes split across two reads, with optional early EOF. This is parity only and excludes sample values and recognition.
CONSTANT GuardPresent
VARIABLES phase, odd
vars == <<phase, odd>>
Init == phase = "No pending byte" /\ odd = FALSE

First == /\ phase = "No pending byte"
    /\ phase' = "Half sample"
    /\ odd' = TRUE
Second == /\ phase = "Half sample"
    /\ phase' = "Full sample"
    /\ odd' = FALSE
Reject == /\ phase = "Half sample"
    /\ GuardPresent
    /\ phase' = "Truncated"
    /\ UNCHANGED odd
Discard == /\ phase = "Half sample"
    /\ ~GuardPresent
    /\ phase' = "Stream complete"
    /\ UNCHANGED odd
Finish == /\ phase = "Full sample"
    /\ phase' = "Stream complete"
    /\ UNCHANGED odd
Done == phase \in {"Stream complete", "Truncated"} /\ UNCHANGED vars

Next == First
     \/ Second
     \/ Reject
     \/ Discard
     \/ Finish
     \/ Done
PcmSafety == phase = "Stream complete" => ~odd
====
