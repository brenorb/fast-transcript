---- MODULE Recorder ----
\* src/recording.rs — run_session, Active::start
\* Control mode with one microphone, two commands and successful initial capture. A replacement attempt is observable before the device opens. Worker loading and audio quality are excluded.
CONSTANT GuardPresent
VARIABLES phase, busy
vars == <<phase, busy>>
Init == phase = "Idle" /\ busy = FALSE

Start == /\ phase = "Idle"
    /\ phase' = "New capture attempted"
    /\ UNCHANGED busy
Open == /\ phase = "New capture attempted"
    /\ phase' = "Recording"
    /\ UNCHANGED busy
Again == /\ phase = "Recording"
    /\ phase' = "Duplicate start"
    /\ busy' = TRUE
Reject == /\ phase = "Duplicate start"
    /\ GuardPresent
    /\ phase' = "Original retained"
    /\ UNCHANGED busy
Replace == /\ phase = "Duplicate start"
    /\ ~GuardPresent
    /\ phase' = "New capture attempted"
    /\ UNCHANGED busy
Stop == /\ phase = "Recording"
    /\ phase' = "Processing"
    /\ UNCHANGED busy
Complete == /\ phase = "Processing"
    /\ phase' = "Result ready"
    /\ UNCHANGED busy
Cancel == /\ phase = "Recording"
    /\ phase' = "Cancelled"
    /\ UNCHANGED busy
Done == phase \in {"Cancelled", "Original retained", "Result ready"} /\ UNCHANGED vars

Next == Start
     \/ Open
     \/ Again
     \/ Reject
     \/ Replace
     \/ Stop
     \/ Complete
     \/ Cancel
     \/ Done
RecorderSafety == phase = "New capture attempted" => ~busy
====
