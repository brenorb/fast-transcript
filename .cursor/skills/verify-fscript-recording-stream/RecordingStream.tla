---- MODULE RecordingStream ----
\* desktop/Sources/FastTranscriptClient/RecordingStream.swift — append, finish
\* Two distinct IDs and one active session. All envelope, sequence and result fields are valid. No worker crashes.
CONSTANT GuardPresent
VARIABLES phase, wrongClip
vars == <<phase, wrongClip>>
Init == phase = "Loading" /\ wrongClip = FALSE

Ready == /\ phase = "Loading"
    /\ phase' = "Idle"
    /\ UNCHANGED wrongClip
Record == /\ phase = "Idle"
    /\ phase' = "Recording"
    /\ UNCHANGED wrongClip
Release == /\ phase = "Recording"
    /\ phase' = "Processing"
    /\ UNCHANGED wrongClip
Correct == /\ phase = "Processing"
    /\ phase' = "Result accepted"
    /\ UNCHANGED wrongClip
Mismatch == /\ phase = "Processing"
    /\ phase' = "Other result"
    /\ wrongClip' = TRUE
Reject == /\ phase = "Other result"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED wrongClip
Wrong == /\ phase = "Other result"
    /\ ~GuardPresent
    /\ phase' = "Result accepted"
    /\ UNCHANGED wrongClip
Done == phase \in {"Rejected", "Result accepted"} /\ UNCHANGED vars

Next == Ready
     \/ Record
     \/ Release
     \/ Correct
     \/ Mismatch
     \/ Reject
     \/ Wrong
     \/ Done
RecordingStreamSafety == phase = "Result accepted" => ~wrongClip
====
