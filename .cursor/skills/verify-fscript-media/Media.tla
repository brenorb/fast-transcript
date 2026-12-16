---- MODULE Media ----
\* desktop/Sources/FastTranscriptApp/Workspace.swift — start, cancel, finishOperation
\* One admitted job with a valid event stream, one cancellation while processing and one exit. This checks publication of the completed document, not deletion of CLI output.
CONSTANT GuardPresent
VARIABLES phase, cancelled
vars == <<phase, cancelled>>
Init == phase = "Media selected" /\ cancelled = FALSE

Start == /\ phase = "Media selected"
    /\ phase' = "Preparing"
    /\ UNCHANGED cancelled
Ready == /\ phase = "Preparing"
    /\ phase' = "Transcribing"
    /\ UNCHANGED cancelled
Update == /\ phase = "Transcribing"
    /\ phase' = "Preview visible"
    /\ UNCHANGED cancelled
More == /\ phase = "Preview visible"
    /\ phase' = "Preview visible"
    /\ UNCHANGED cancelled
Cancel == /\ phase = "Preview visible"
    /\ phase' = "Cancel requested"
    /\ cancelled' = TRUE
Retain == /\ phase = "Cancel requested"
    /\ GuardPresent
    /\ phase' = "Cancelled with text"
    /\ UNCHANGED cancelled
Late == /\ phase = "Cancel requested"
    /\ ~GuardPresent
    /\ phase' = "Document ready"
    /\ UNCHANGED cancelled
Complete == /\ phase = "Preview visible"
    /\ phase' = "Document ready"
    /\ UNCHANGED cancelled
Fail == /\ phase = "Preview visible"
    /\ phase' = "Job failed"
    /\ UNCHANGED cancelled
Done == phase \in {"Cancelled with text", "Document ready", "Job failed"} /\ UNCHANGED vars

Next == Start
     \/ Ready
     \/ Update
     \/ More
     \/ Cancel
     \/ Retain
     \/ Late
     \/ Complete
     \/ Fail
     \/ Done
MediaSafety == phase = "Document ready" => ~cancelled
====
