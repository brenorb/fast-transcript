---- MODULE Admission ----
\* desktop/Sources/FastTranscriptApp/AutomaticMeetingController.swift — start, suppress, stopWatching
\* One watcher generation, one offer, no pending suppression and one suspension while reserving the workspace. The check ends at dispatch, before pipe delivery.
CONSTANT GuardPresent
VARIABLES phase, stopPending
vars == <<phase, stopPending>>
Init == phase = "Watching" /\ stopPending = FALSE

Offer == /\ phase = "Watching"
    /\ phase' = "Reserving workspace"
    /\ UNCHANGED stopPending
Stop == /\ phase = "Reserving workspace"
    /\ phase' = "Stop requested"
    /\ stopPending' = TRUE
Busy == /\ phase = "Reserving workspace"
    /\ phase' = "Released"
    /\ UNCHANGED stopPending
Reserve == /\ phase = "Reserving workspace"
    /\ phase' = "Accept sent"
    /\ UNCHANGED stopPending
Drop == /\ phase = "Stop requested"
    /\ GuardPresent
    /\ phase' = "Released"
    /\ UNCHANGED stopPending
Late == /\ phase = "Stop requested"
    /\ ~GuardPresent
    /\ phase' = "Accept sent"
    /\ UNCHANGED stopPending
Done == phase \in {"Accept sent", "Released"} /\ UNCHANGED vars

Next == Offer
     \/ Stop
     \/ Busy
     \/ Reserve
     \/ Drop
     \/ Late
     \/ Done
AdmissionSafety == phase = "Accept sent" => ~stopPending
====
