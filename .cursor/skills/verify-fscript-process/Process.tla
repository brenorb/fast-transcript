---- MODULE Process ----
\* desktop/Sources/FastTranscriptClient/CLIProcess.swift — claim, launched, cancel, exited
\* One process and one cancel, with launch succeeding. Each locked decision is one step. Signal delivery, PID reuse and reaping are outside the bound.
CONSTANT GuardPresent
VARIABLES phase, cancelled
vars == <<phase, cancelled>>
Init == phase = "Launching" /\ cancelled = FALSE

Early == /\ phase = "Launching"
    /\ phase' = "Cancellation pending"
    /\ cancelled' = TRUE
Start == /\ phase = "Launching"
    /\ phase' = "Running without signal"
    /\ UNCHANGED cancelled
Cancel == /\ phase = "Running without signal"
    /\ phase' = "Termination requested"
    /\ cancelled' = TRUE
Finish == /\ phase = "Running without signal"
    /\ phase' = "Exited"
    /\ UNCHANGED cancelled
Forward == /\ phase = "Cancellation pending"
    /\ GuardPresent
    /\ phase' = "Termination requested"
    /\ UNCHANGED cancelled
Miss == /\ phase = "Cancellation pending"
    /\ ~GuardPresent
    /\ phase' = "Running without signal"
    /\ UNCHANGED cancelled
Stop == /\ phase = "Termination requested"
    /\ phase' = "Exited"
    /\ UNCHANGED cancelled
Done == phase \in {"Exited"} /\ UNCHANGED vars

Next == Early
     \/ Start
     \/ Cancel
     \/ Finish
     \/ Forward
     \/ Miss
     \/ Stop
     \/ Done
ProcessSafety == phase = "Running without signal" => ~cancelled
====
