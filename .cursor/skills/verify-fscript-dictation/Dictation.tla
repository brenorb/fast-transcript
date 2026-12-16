---- MODULE Dictation ----
\* desktop/Sources/FastTranscriptApp/DictationController.swift — begin, end, receive, startClip, stopClip
\* One shortcut press, one worker and one release. Permission and startup can fail. Toggle, retries and clipboard delivery are separate.
CONSTANT GuardPresent
VARIABLES phase, releasedCold
vars == <<phase, releasedCold>>
Init == phase = "Idle" /\ releasedCold = FALSE

Press == /\ phase = "Idle"
    /\ phase' = "Preparing dictation"
    /\ UNCHANGED releasedCold
Release == /\ phase = "Preparing dictation"
    /\ phase' = "Released while loading"
    /\ releasedCold' = TRUE
Deny == /\ phase = "Preparing dictation"
    /\ phase' = "Unavailable"
    /\ UNCHANGED releasedCold
Ready == /\ phase = "Preparing dictation"
    /\ phase' = "Starting microphone"
    /\ UNCHANGED releasedCold
Wait == /\ phase = "Released while loading"
    /\ GuardPresent
    /\ phase' = "Ready for next clip"
    /\ UNCHANGED releasedCold
Late == /\ phase = "Released while loading"
    /\ ~GuardPresent
    /\ phase' = "Starting microphone"
    /\ UNCHANGED releasedCold
Opened == /\ phase = "Starting microphone"
    /\ phase' = "Listening"
    /\ UNCHANGED releasedCold
Early == /\ phase = "Starting microphone"
    /\ phase' = "Stop pending"
    /\ UNCHANGED releasedCold
Ack == /\ phase = "Stop pending"
    /\ phase' = "Transcribing"
    /\ UNCHANGED releasedCold
Stop == /\ phase = "Listening"
    /\ phase' = "Transcribing"
    /\ UNCHANGED releasedCold
Complete == /\ phase = "Transcribing"
    /\ phase' = "Ready for next clip"
    /\ UNCHANGED releasedCold
Done == phase \in {"Ready for next clip", "Unavailable"} /\ UNCHANGED vars

Next == Press
     \/ Release
     \/ Deny
     \/ Ready
     \/ Wait
     \/ Late
     \/ Opened
     \/ Early
     \/ Ack
     \/ Stop
     \/ Complete
     \/ Done
DictationSafety == phase = "Starting microphone" => ~releasedCold
====
