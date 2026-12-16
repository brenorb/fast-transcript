---- MODULE LiveReader ----
\* desktop/Sources/FastTranscriptApp/TranscriptReader.swift — TranscriptScrollState.observe, Probe.movedUp, onPreferenceChange
\* One queued follow and a detectable gesture before the next geometry sample. Assumes an attached probe, no competing queued work and a valid clip view. Saved documents use a different reader.
CONSTANT GuardPresent
VARIABLES phase, moved
vars == <<phase, moved>>
Init == phase = "Following speech" /\ moved = FALSE

Grow == /\ phase = "Following speech"
    /\ phase' = "Follow queued"
    /\ UNCHANGED moved
Run == /\ phase = "Follow queued"
    /\ phase' = "Follow executed"
    /\ UNCHANGED moved
Gesture == /\ phase = "Follow queued"
    /\ phase' = "Scrolled up"
    /\ moved' = TRUE
Check == /\ phase = "Scrolled up"
    /\ GuardPresent
    /\ phase' = "Reading earlier text"
    /\ UNCHANGED moved
Override == /\ phase = "Scrolled up"
    /\ ~GuardPresent
    /\ phase' = "Follow executed"
    /\ UNCHANGED moved
Resume == /\ phase = "Reading earlier text"
    /\ phase' = "Following speech"
    /\ moved' = FALSE
NextSample == /\ phase = "Follow executed"
    /\ phase' = "Following speech"
    /\ UNCHANGED moved

Next == Grow
     \/ Run
     \/ Gesture
     \/ Check
     \/ Override
     \/ Resume
     \/ NextSample
LiveReaderSafety == phase = "Follow executed" => ~moved
====
