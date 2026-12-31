---- MODULE Bootstrap ----
\* desktop/Sources/FastTranscriptApp/Workspace.swift — bootstrap, start
\* One pending URL during startup, one bootstrap attempt, successful or failed. The check ends at scheduling, before the yielding task runs.
CONSTANT GuardPresent
VARIABLES phase, failed
vars == <<phase, failed>>
Init == phase = "Opening app" /\ failed = FALSE

Drop == /\ phase = "Opening app"
    /\ phase' = "Media queued"
    /\ UNCHANGED failed
Error == /\ phase = "Media queued"
    /\ phase' = "Setup failed"
    /\ failed' = TRUE
Retain == /\ phase = "Setup failed"
    /\ GuardPresent
    /\ phase' = "Waiting for retry"
    /\ UNCHANGED failed
Dispatch == /\ phase = "Setup failed"
    /\ ~GuardPresent
    /\ phase' = "Start scheduled"
    /\ UNCHANGED failed
Ready == /\ phase = "Media queued"
    /\ phase' = "Start scheduled"
    /\ UNCHANGED failed
Done == phase \in {"Start scheduled", "Waiting for retry"} /\ UNCHANGED vars

Next == Drop
     \/ Error
     \/ Retain
     \/ Dispatch
     \/ Ready
     \/ Done
BootstrapSafety == phase = "Start scheduled" => ~failed
====
