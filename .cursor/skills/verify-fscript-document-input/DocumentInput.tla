---- MODULE DocumentInput ----
\* src/notes_input.rs — unwrap_completed
\* One version-one event with a result-shaped payload. Native documents, plain text and JSON syntax errors are excluded.
CONSTANT GuardPresent
VARIABLES phase, partial
vars == <<phase, partial>>
Init == phase = "Envelope" /\ partial = FALSE

Complete == /\ phase = "Envelope"
    /\ phase' = "Result extracted"
    /\ UNCHANGED partial
Update == /\ phase = "Envelope"
    /\ phase' = "Update received"
    /\ partial' = TRUE
Reject == /\ phase = "Update received"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED partial
Mistake == /\ phase = "Update received"
    /\ ~GuardPresent
    /\ phase' = "Result extracted"
    /\ UNCHANGED partial
Done == phase \in {"Rejected", "Result extracted"} /\ UNCHANGED vars

Next == Complete
     \/ Update
     \/ Reject
     \/ Mistake
     \/ Done
DocumentInputSafety == phase = "Result extracted" => ~partial
====
