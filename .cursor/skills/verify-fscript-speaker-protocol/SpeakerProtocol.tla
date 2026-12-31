---- MODULE SpeakerProtocol ----
\* speakers/Sources/SpeakerProtocol/Protocol.swift — AudioTimeline.accept
\* One finish request and one valid contiguous audio packet on either side. Model inference and serialization limits are outside scope.
CONSTANT GuardPresent
VARIABLES phase, finished
vars == <<phase, finished>>
Init == phase = "Ready" /\ finished = FALSE

Input == /\ phase = "Ready"
    /\ phase' = "Audio accepted"
    /\ UNCHANGED finished
Close == /\ phase = "Audio accepted"
    /\ phase' = "Finished"
    /\ finished' = TRUE
Reject == /\ phase = "Finished"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED finished
Late == /\ phase = "Finished"
    /\ ~GuardPresent
    /\ phase' = "Audio accepted"
    /\ UNCHANGED finished
Done == phase \in {"Rejected"} /\ UNCHANGED vars

Next == Input
     \/ Close
     \/ Reject
     \/ Late
     \/ Done
SpeakerProtocolSafety == phase = "Audio accepted" => ~finished
====
