---- MODULE SavedReader ----
\* desktop/Sources/FastTranscriptApp/SearchableDocument.swift — DocumentFind.perform, DocumentScrollView.layout
\* One key window with a mounted, available reader. Tests cover scrolling separately. TextKit geometry, search results and event routing after dispatch are excluded.
CONSTANT GuardPresent
VARIABLES phase, sheet
vars == <<phase, sheet>>
Init == phase = "Reading" /\ sheet = FALSE

Scroll == /\ phase = "Reading"
    /\ phase' = "Reading"
    /\ UNCHANGED sheet
Sheet == /\ phase = "Reading"
    /\ phase' = "Export panel"
    /\ sheet' = TRUE
Search == /\ phase = "Reading"
    /\ phase' = "Find dispatched"
    /\ UNCHANGED sheet
Blocked == /\ phase = "Export panel"
    /\ GuardPresent
    /\ phase' = "Panel keeps focus"
    /\ UNCHANGED sheet
Steal == /\ phase = "Export panel"
    /\ ~GuardPresent
    /\ phase' = "Find dispatched"
    /\ UNCHANGED sheet
Done == phase \in {"Find dispatched", "Panel keeps focus"} /\ UNCHANGED vars

Next == Scroll
     \/ Sheet
     \/ Search
     \/ Blocked
     \/ Steal
     \/ Done
SavedReaderSafety == phase = "Find dispatched" => ~sheet
====
