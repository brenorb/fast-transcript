---- MODULE Framing ----
\* desktop/Sources/FastTranscriptClient/JSONLines.swift — append, finish
\* One nonblank line and its optional newline. Whitespace-only suffixes, decoding and event validation are independent.
CONSTANT GuardPresent
VARIABLES phase, partial
vars == <<phase, partial>>
Init == phase = "Waiting" /\ partial = FALSE

Read == /\ phase = "Waiting"
    /\ phase' = "Pending bytes"
    /\ partial' = TRUE
Delimiter == /\ phase = "Pending bytes"
    /\ phase' = "Line delivered"
    /\ partial' = FALSE
End == /\ phase = "Line delivered"
    /\ phase' = "Clean exit"
    /\ UNCHANGED partial
Reject == /\ phase = "Pending bytes"
    /\ GuardPresent
    /\ phase' = "Truncated"
    /\ UNCHANGED partial
Miss == /\ phase = "Pending bytes"
    /\ ~GuardPresent
    /\ phase' = "Clean exit"
    /\ UNCHANGED partial
Done == phase \in {"Clean exit", "Truncated"} /\ UNCHANGED vars

Next == Read
     \/ Delimiter
     \/ End
     \/ Reject
     \/ Miss
     \/ Done
FramingSafety == phase = "Clean exit" => ~partial
====
