---- MODULE Draft ----
\* desktop/Sources/FastTranscriptApp/LiveMeetingDraft.swift — update, styled
\* One provisional word above a fixed boundary and an identical or revised next hypothesis. Speaker colors and the full multiword suffix are abstracted.
CONSTANT GuardPresent
VARIABLES phase, advanced
vars == <<phase, advanced>>
Init == phase = "Waiting" /\ advanced = FALSE

Hear == /\ phase = "Waiting"
    /\ phase' = "Gray word"
    /\ UNCHANGED advanced
Reflow == /\ phase = "Gray word"
    /\ GuardPresent
    /\ phase' = "Gray word"
    /\ UNCHANGED advanced
Wrong == /\ phase = "Gray word"
    /\ ~GuardPresent
    /\ phase' = "Word stable"
    /\ UNCHANGED advanced
Agree == /\ phase = "Gray word"
    /\ phase' = "Word stable"
    /\ advanced' = TRUE
Revise == /\ phase = "Gray word"
    /\ phase' = "Gray word"
    /\ UNCHANGED advanced
Done == phase \in {"Word stable"} /\ UNCHANGED vars

Next == Hear
     \/ Reflow
     \/ Wrong
     \/ Agree
     \/ Revise
     \/ Done
DraftSafety == phase = "Word stable" => advanced
====
