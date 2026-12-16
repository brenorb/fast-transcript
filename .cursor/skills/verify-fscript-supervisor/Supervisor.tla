---- MODULE Supervisor ----
\* src/job.rs — run, Worker::terminate
\* Unix worker with finish on interrupt enabled, no external cancellation and up to two distinct interrupt observations. Signal delivery and worker cleanup are omitted.
CONSTANT GuardPresent
VARIABLES phase, second
vars == <<phase, second>>
Init == phase = "Recording" /\ second = FALSE

Interrupt == /\ phase = "Recording"
    /\ phase' = "Stop requested"
    /\ UNCHANGED second
Grace == /\ phase = "Stop requested"
    /\ GuardPresent
    /\ phase' = "Finishing"
    /\ UNCHANGED second
TooSoon == /\ phase = "Stop requested"
    /\ ~GuardPresent
    /\ phase' = "Forced cancellation"
    /\ UNCHANGED second
Exit == /\ phase = "Finishing"
    /\ phase' = "Completed"
    /\ UNCHANGED second
Cancel == /\ phase = "Finishing"
    /\ phase' = "Forced cancellation"
    /\ second' = TRUE
Done == phase \in {"Completed", "Forced cancellation"} /\ UNCHANGED vars

Next == Interrupt
     \/ Grace
     \/ TooSoon
     \/ Exit
     \/ Cancel
     \/ Done
SupervisorSafety == phase = "Forced cancellation" => second
====
