---- MODULE Layout ----
\* desktop/Sources/FastTranscriptApp/Workspace.swift — meetingEvent, flushMeetingLayout
\* Two consecutive reflows before the 400 ms deadline, one pending snapshot and a possible completion. Elapsed wall time and pixel placement are excluded.
CONSTANT GuardPresent
VARIABLES phase, queued
vars == <<phase, queued>>
Init == phase = "Reading" /\ queued = FALSE

Reflow == /\ phase = "Reading"
    /\ phase' = "Timer created"
    /\ UNCHANGED queued
Queue == /\ phase = "Timer created"
    /\ phase' = "Pending layout"
    /\ queued' = TRUE
Replace == /\ phase = "Pending layout"
    /\ GuardPresent
    /\ phase' = "Pending layout"
    /\ UNCHANGED queued
Duplicate == /\ phase = "Pending layout"
    /\ ~GuardPresent
    /\ phase' = "Timer created"
    /\ UNCHANGED queued
Fire == /\ phase = "Pending layout"
    /\ phase' = "Reading"
    /\ queued' = FALSE
Finish == /\ phase = "Pending layout"
    /\ phase' = "Final transcript"
    /\ UNCHANGED queued
Done == phase \in {"Final transcript"} /\ UNCHANGED vars

Next == Reflow
     \/ Queue
     \/ Replace
     \/ Duplicate
     \/ Fire
     \/ Finish
     \/ Done
LayoutSafety == phase = "Timer created" => ~queued
====
