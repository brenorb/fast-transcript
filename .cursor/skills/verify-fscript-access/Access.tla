---- MODULE Access ----
\* src/clipboard.rs — resolve_access
\* One CLI inspection and an optional explicit request. The second permission sample may differ. The desktop preference is a separate client.
CONSTANT GuardPresent
VARIABLES phase, explicit
vars == <<phase, explicit>>
Init == phase = "Checking access" /\ explicit = FALSE

Granted == /\ phase = "Checking access"
    /\ phase' = "Allowed"
    /\ UNCHANGED explicit
Inspect == /\ phase = "Checking access"
    /\ phase' = "Status only"
    /\ UNCHANGED explicit
Leave == /\ phase = "Status only"
    /\ GuardPresent
    /\ phase' = "Denied"
    /\ UNCHANGED explicit
Surprise == /\ phase = "Status only"
    /\ ~GuardPresent
    /\ phase' = "Prompt requested"
    /\ UNCHANGED explicit
Ask == /\ phase = "Checking access"
    /\ phase' = "Prompt requested"
    /\ explicit' = TRUE
Grant == /\ phase = "Prompt requested"
    /\ phase' = "Allowed"
    /\ UNCHANGED explicit
Refuse == /\ phase = "Prompt requested"
    /\ phase' = "Denied"
    /\ UNCHANGED explicit
Done == phase \in {"Allowed", "Denied"} /\ UNCHANGED vars

Next == Granted
     \/ Inspect
     \/ Leave
     \/ Surprise
     \/ Ask
     \/ Grant
     \/ Refuse
     \/ Done
AccessSafety == phase = "Prompt requested" => explicit
====
