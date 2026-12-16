---- MODULE SpeakerWorker ----
\* src/meetings/speakers.rs — advance, confirmation
\* One ready helper and one pending nonterminal request. Other checks including the confirmation cursor and turn bounds pass.
CONSTANT GuardPresent
VARIABLES phase, mismatch
vars == <<phase, mismatch>>
Init == phase = "Starting helper" /\ mismatch = FALSE

ReadyEvent == /\ phase = "Starting helper"
    /\ phase' = "Ready"
    /\ UNCHANGED mismatch
Send == /\ phase = "Ready"
    /\ phase' = "Waiting for speaker turns"
    /\ UNCHANGED mismatch
Correct == /\ phase = "Waiting for speaker turns"
    /\ phase' = "Update accepted"
    /\ UNCHANGED mismatch
Old == /\ phase = "Waiting for speaker turns"
    /\ phase' = "Stale response"
    /\ mismatch' = TRUE
Reject == /\ phase = "Stale response"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED mismatch
Wrong == /\ phase = "Stale response"
    /\ ~GuardPresent
    /\ phase' = "Update accepted"
    /\ UNCHANGED mismatch
Done == phase \in {"Rejected", "Update accepted"} /\ UNCHANGED vars

Next == ReadyEvent
     \/ Send
     \/ Correct
     \/ Old
     \/ Reject
     \/ Wrong
     \/ Done
SpeakerWorkerSafety == phase = "Update accepted" => ~mismatch
====
