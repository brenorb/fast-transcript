---- MODULE Workspace ----
\* desktop/Sources/FastTranscriptApp/Workspace.swift — dictationCompleted
\* One nonempty result, no ordinary job and no shutdown. The late callback is injected at the handler boundary. Normal admission may prevent this overlap.
CONSTANT GuardPresent
VARIABLES phase, meetingActive
vars == <<phase, meetingActive>>
Init == phase = "Clip processing" /\ meetingActive = FALSE

Begin == /\ phase = "Clip processing"
    /\ phase' = "Meeting active"
    /\ meetingActive' = TRUE
Finish == /\ phase = "Clip processing"
    /\ phase' = "Dictation delivered"
    /\ UNCHANGED meetingActive
Ignore == /\ phase = "Meeting active"
    /\ GuardPresent
    /\ phase' = "Clip ignored"
    /\ UNCHANGED meetingActive
Overlap == /\ phase = "Meeting active"
    /\ ~GuardPresent
    /\ phase' = "Dictation delivered"
    /\ UNCHANGED meetingActive
Done == phase \in {"Clip ignored", "Dictation delivered"} /\ UNCHANGED vars

Next == Begin
     \/ Finish
     \/ Ignore
     \/ Overlap
     \/ Done
WorkspaceSafety == phase = "Dictation delivered" => ~meetingActive
====
