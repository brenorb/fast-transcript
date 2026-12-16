---- MODULE Startup ----
\* desktop/Sources/FastTranscriptApp/SingleApplication.swift — ApplicationStartup.resolve, wait
\* One startup object and two competing resolve calls. OS file locks, peer election and application termination are external.
CONSTANT GuardPresent
VARIABLES phase, secondary
vars == <<phase, secondary>>
Init == phase = "Waiting" /\ secondary = FALSE

Reject == /\ phase = "Waiting"
    /\ phase' = "Secondary"
    /\ secondary' = TRUE
Grant == /\ phase = "Waiting"
    /\ phase' = "Primary"
    /\ UNCHANGED secondary
Ignore == /\ phase = "Secondary"
    /\ GuardPresent
    /\ phase' = "Secondary"
    /\ UNCHANGED secondary
Change == /\ phase = "Secondary"
    /\ ~GuardPresent
    /\ phase' = "Primary"
    /\ UNCHANGED secondary
Done == phase \in {"Primary"} /\ UNCHANGED vars

Next == Reject
     \/ Grant
     \/ Ignore
     \/ Change
     \/ Done
StartupSafety == phase = "Primary" => ~secondary
====
