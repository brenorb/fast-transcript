---- MODULE Notes ----
\* src/notes.rs — generate
\* One local agent child and one output path. A failing process can leave valid UTF-8 content. Prompt correctness and actual remote processing are excluded.
CONSTANT GuardPresent
VARIABLES phase, failed
vars == <<phase, failed>>
Init == phase = "Transcript ready" /\ failed = FALSE

Start == /\ phase = "Transcript ready"
    /\ phase' = "Agent running"
    /\ UNCHANGED failed
Timeout == /\ phase = "Agent running"
    /\ phase' = "No notes"
    /\ UNCHANGED failed
ExitBad == /\ phase = "Agent running"
    /\ phase' = "Agent failed"
    /\ failed' = TRUE
ExitOk == /\ phase = "Agent running"
    /\ phase' = "Read response"
    /\ UNCHANGED failed
Reject == /\ phase = "Agent failed"
    /\ GuardPresent
    /\ phase' = "No notes"
    /\ UNCHANGED failed
Ignore == /\ phase = "Agent failed"
    /\ ~GuardPresent
    /\ phase' = "Read response"
    /\ UNCHANGED failed
Empty == /\ phase = "Read response"
    /\ phase' = "No notes"
    /\ UNCHANGED failed
Save == /\ phase = "Read response"
    /\ phase' = "Notes saved"
    /\ UNCHANGED failed
Done == phase \in {"No notes", "Notes saved"} /\ UNCHANGED vars

Next == Start
     \/ Timeout
     \/ ExitBad
     \/ ExitOk
     \/ Reject
     \/ Ignore
     \/ Empty
     \/ Save
     \/ Done
NotesSafety == phase = "Notes saved" => ~failed
====
