---- MODULE ReadingChanges ----
\* desktop/Sources/FastTranscriptClient/ReadingChanges.swift — ReadingState.apply, applying
\* One accepted revision and one later well-formed splice with a higher result revision. Offsets fit both snapshots. No transport failures.
CONSTANT GuardPresent
VARIABLES phase, stale
vars == <<phase, stale>>
Init == phase = "Reading" /\ stale = FALSE

Fresh == /\ phase = "Reading"
    /\ phase' = "Current base"
    /\ UNCHANGED stale
Late == /\ phase = "Reading"
    /\ phase' = "Stale base"
    /\ stale' = TRUE
Apply == /\ phase = "Current base"
    /\ phase' = "Update applied"
    /\ UNCHANGED stale
Reject == /\ phase = "Stale base"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED stale
Wrong == /\ phase = "Stale base"
    /\ ~GuardPresent
    /\ phase' = "Update applied"
    /\ UNCHANGED stale
Done == phase \in {"Rejected", "Update applied"} /\ UNCHANGED vars

Next == Fresh
     \/ Late
     \/ Apply
     \/ Reject
     \/ Wrong
     \/ Done
ReadingChangesSafety == phase = "Update applied" => ~stale
====
