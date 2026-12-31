---- MODULE Meeting ----
\* desktop/Sources/FastTranscriptApp/MeetingController.swift — start, stop, present, finishSuccessful
\* One live session through a normal completion or an early stop. The model checks sending start, not capture hardware, errors after start or replay.
CONSTANT GuardPresent
VARIABLES phase, stoppedEarly
vars == <<phase, stoppedEarly>>
Init == phase = "Idle" /\ stoppedEarly = FALSE

Start == /\ phase = "Idle"
    /\ phase' = "Preparing"
    /\ UNCHANGED stoppedEarly
Early == /\ phase = "Preparing"
    /\ phase' = "Stopped before ready"
    /\ stoppedEarly' = TRUE
Abort == /\ phase = "Stopped before ready"
    /\ GuardPresent
    /\ phase' = "No recording"
    /\ UNCHANGED stoppedEarly
Late == /\ phase = "Stopped before ready"
    /\ ~GuardPresent
    /\ phase' = "Start requested"
    /\ UNCHANGED stoppedEarly
Ready == /\ phase = "Preparing"
    /\ phase' = "Start requested"
    /\ UNCHANGED stoppedEarly
Capture == /\ phase = "Start requested"
    /\ phase' = "Recording"
    /\ UNCHANGED stoppedEarly
Stop == /\ phase = "Recording"
    /\ phase' = "Finishing"
    /\ UNCHANGED stoppedEarly
Save == /\ phase = "Finishing"
    /\ phase' = "Audio saved"
    /\ UNCHANGED stoppedEarly
Complete == /\ phase = "Audio saved"
    /\ phase' = "Transcript ready"
    /\ UNCHANGED stoppedEarly
Exit == /\ phase = "Transcript ready"
    /\ phase' = "Meeting complete"
    /\ UNCHANGED stoppedEarly
ErrorExit == /\ phase = "Transcript ready"
    /\ phase' = "Failed"
    /\ UNCHANGED stoppedEarly
Done == phase \in {"Failed", "Meeting complete", "No recording"} /\ UNCHANGED vars

Next == Start
     \/ Early
     \/ Abort
     \/ Late
     \/ Ready
     \/ Capture
     \/ Stop
     \/ Save
     \/ Complete
     \/ Exit
     \/ ErrorExit
     \/ Done
MeetingSafety == phase = "Start requested" => ~stoppedEarly
====
