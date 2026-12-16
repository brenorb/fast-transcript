---- MODULE MeetingStream ----
\* desktop/Sources/FastTranscriptClient/MeetingStream.swift — append, finish
\* One valid session with matching IDs and well-formed payloads. Model readiness and audio persistence may arrive in either order. OS durability is a separate contract.
CONSTANT GuardPresent
VARIABLES phase, durable
vars == <<phase, durable>>
Init == phase = "Session started" /\ durable = FALSE

Load == /\ phase = "Session started"
    /\ phase' = "Model ready"
    /\ UNCHANGED durable
SaveFirst == /\ phase = "Session started"
    /\ phase' = "Audio available"
    /\ durable' = TRUE
Save == /\ phase = "Model ready"
    /\ phase' = "Both ready"
    /\ durable' = TRUE
LoadAfter == /\ phase = "Audio available"
    /\ phase' = "Both ready"
    /\ durable' = TRUE
Premature == /\ phase = "Model ready"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED durable
AcceptEarly == /\ phase = "Model ready"
    /\ ~GuardPresent
    /\ phase' = "Completed"
    /\ UNCHANGED durable
Finish == /\ phase = "Both ready"
    /\ phase' = "Completed"
    /\ UNCHANGED durable
Fail == /\ phase = "Both ready"
    /\ phase' = "Recognition failed"
    /\ UNCHANGED durable
Done == phase \in {"Completed", "Recognition failed", "Rejected"} /\ UNCHANGED vars

Next == Load
     \/ SaveFirst
     \/ Save
     \/ LoadAfter
     \/ Premature
     \/ AcceptEarly
     \/ Finish
     \/ Fail
     \/ Done
MeetingStreamSafety == phase = "Completed" => durable
====
