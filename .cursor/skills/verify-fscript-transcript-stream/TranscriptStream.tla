---- MODULE TranscriptStream ----
\* desktop/Sources/FastTranscriptClient/TranscriptStream.swift — append, finish
\* Two job IDs and one update with valid envelope and sequence. JSON decoding, chunk boundaries and job exit are separate.
CONSTANT GuardPresent
VARIABLES phase, otherJob
vars == <<phase, otherJob>>
Init == phase = "Waiting" /\ otherJob = FALSE

Start == /\ phase = "Waiting"
    /\ phase' = "Job active"
    /\ UNCHANGED otherJob
Update == /\ phase = "Job active"
    /\ phase' = "Text accepted"
    /\ UNCHANGED otherJob
Mix == /\ phase = "Job active"
    /\ phase' = "Unexpected ID"
    /\ otherJob' = TRUE
Reject == /\ phase = "Unexpected ID"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED otherJob
Wrong == /\ phase = "Unexpected ID"
    /\ ~GuardPresent
    /\ phase' = "Text accepted"
    /\ UNCHANGED otherJob
Done == phase \in {"Rejected", "Text accepted"} /\ UNCHANGED vars

Next == Start
     \/ Update
     \/ Mix
     \/ Reject
     \/ Wrong
     \/ Done
TranscriptStreamSafety == phase = "Text accepted" => ~otherJob
====
