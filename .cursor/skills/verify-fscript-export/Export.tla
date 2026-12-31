---- MODULE Export ----
\* desktop/Sources/FastTranscriptApp/Workspace.swift — export
\* One save panel and one competing job before the main actor callback. Job remains active until the decision. The destination write is covered by delivery.
CONSTANT GuardPresent
VARIABLES phase, becameBusy
vars == <<phase, becameBusy>>
Init == phase = "Document ready" /\ becameBusy = FALSE

Open == /\ phase = "Document ready"
    /\ phase' = "Save panel"
    /\ UNCHANGED becameBusy
Cancel == /\ phase = "Save panel"
    /\ phase' = "Dismissed"
    /\ UNCHANGED becameBusy
Confirm == /\ phase = "Save panel"
    /\ phase' = "Checking workspace"
    /\ UNCHANGED becameBusy
Compete == /\ phase = "Save panel"
    /\ phase' = "Workspace occupied"
    /\ becameBusy' = TRUE
Reject == /\ phase = "Workspace occupied"
    /\ GuardPresent
    /\ phase' = "Dismissed"
    /\ UNCHANGED becameBusy
Overlap == /\ phase = "Workspace occupied"
    /\ ~GuardPresent
    /\ phase' = "Export started"
    /\ UNCHANGED becameBusy
Begin == /\ phase = "Checking workspace"
    /\ phase' = "Export started"
    /\ UNCHANGED becameBusy
Finish == /\ phase = "Export started"
    /\ phase' = "Saved"
    /\ UNCHANGED becameBusy
Fail == /\ phase = "Export started"
    /\ phase' = "Error"
    /\ UNCHANGED becameBusy
Done == phase \in {"Dismissed", "Error", "Saved"} /\ UNCHANGED vars

Next == Open
     \/ Cancel
     \/ Confirm
     \/ Compete
     \/ Reject
     \/ Overlap
     \/ Begin
     \/ Finish
     \/ Fail
     \/ Done
ExportSafety == phase = "Export started" => ~becameBusy
====
