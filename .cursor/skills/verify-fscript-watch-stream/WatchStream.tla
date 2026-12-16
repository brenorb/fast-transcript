---- MODULE WatchStream ----
\* desktop/Sources/FastTranscriptClient/MeetingWatchStream.swift — append, finish
\* Two valid episode numbers and a ready watcher. The second acceptance arrives before session exit. Inner event validation is separate.
CONSTANT GuardPresent
VARIABLES phase, overlap
vars == <<phase, overlap>>
Init == phase = "Watching" /\ overlap = FALSE

First == /\ phase = "Watching"
    /\ phase' = "Session accepted"
    /\ UNCHANGED overlap
NextOffer == /\ phase = "Session accepted"
    /\ phase' = "Another acceptance"
    /\ overlap' = TRUE
Reject == /\ phase = "Another acceptance"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED overlap
Replace == /\ phase = "Another acceptance"
    /\ ~GuardPresent
    /\ phase' = "Session accepted"
    /\ UNCHANGED overlap
Exit == /\ phase = "Session accepted"
    /\ phase' = "Session closed"
    /\ UNCHANGED overlap
Done == phase \in {"Rejected", "Session closed"} /\ UNCHANGED vars

Next == First
     \/ NextOffer
     \/ Reject
     \/ Replace
     \/ Exit
     \/ Done
WatchStreamSafety == phase = "Session accepted" => ~overlap
====
