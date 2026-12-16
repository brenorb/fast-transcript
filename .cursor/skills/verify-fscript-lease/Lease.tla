---- MODULE Lease ----
\* desktop/Sources/FastTranscriptApp/SingleApplication.swift — ApplicationLease.acquire, deinit
\* Two app processes opening the same regular file and a functioning Unix lock. No unlink, process crashes or CLI jobs.
CONSTANT GuardPresent
VARIABLES phase, occupied
vars == <<phase, occupied>>
Init == phase = "Launching" /\ occupied = FALSE

First == /\ phase = "Launching"
    /\ phase' = "Lease granted"
    /\ UNCHANGED occupied
Other == /\ phase = "Launching"
    /\ phase' = "Other instance running"
    /\ occupied' = TRUE
Deny == /\ phase = "Other instance running"
    /\ GuardPresent
    /\ phase' = "Already open"
    /\ UNCHANGED occupied
Skip == /\ phase = "Other instance running"
    /\ ~GuardPresent
    /\ phase' = "Lease granted"
    /\ UNCHANGED occupied
Done == phase \in {"Already open", "Lease granted"} /\ UNCHANGED vars

Next == First
     \/ Other
     \/ Deny
     \/ Skip
     \/ Done
LeaseSafety == phase = "Lease granted" => ~occupied
====
