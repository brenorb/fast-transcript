---- MODULE History ----
\* desktop/Sources/FastTranscriptApp/MeetingHistory.swift — load, latestWithSpeech
\* Two ordered candidates. The older one is readable or absent. Empty includes whitespace. File changes after enumeration and the separate History recovery UI are excluded.
CONSTANT GuardPresent
VARIABLES phase, blank
vars == <<phase, blank>>
Init == phase = "Looking for a meeting" /\ blank = FALSE

Open == /\ phase = "Looking for a meeting"
    /\ phase' = "Newest opened"
    /\ UNCHANGED blank
Silent == /\ phase = "Looking for a meeting"
    /\ phase' = "No speech"
    /\ blank' = TRUE
Skip == /\ phase = "Looking for a meeting"
    /\ phase' = "Try older meeting"
    /\ UNCHANGED blank
Continue == /\ phase = "No speech"
    /\ GuardPresent
    /\ phase' = "Try older meeting"
    /\ UNCHANGED blank
Wrong == /\ phase = "No speech"
    /\ ~GuardPresent
    /\ phase' = "Newest opened"
    /\ UNCHANGED blank
Older == /\ phase = "Try older meeting"
    /\ phase' = "Older opened"
    /\ UNCHANGED blank
NoneLeft == /\ phase = "Try older meeting"
    /\ phase' = "No match"
    /\ UNCHANGED blank
Done == phase \in {"Newest opened", "No match", "Older opened"} /\ UNCHANGED vars

Next == Open
     \/ Silent
     \/ Skip
     \/ Continue
     \/ Wrong
     \/ Older
     \/ NoneLeft
     \/ Done
HistorySafety == phase = "Newest opened" => ~blank
====
