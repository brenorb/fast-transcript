---- MODULE Calendar ----
\* src/calendar.rs — recording_context
\* One automatic recording context lookup, valid window and one permission sample. Explicit list and match commands are independent.
CONSTANT GuardPresent
VARIABLES phase, optedIn
vars == <<phase, optedIn>>
Init == phase = "Meeting saved" /\ optedIn = FALSE

Off == /\ phase = "Meeting saved"
    /\ phase' = "Naming disabled"
    /\ UNCHANGED optedIn
On == /\ phase = "Meeting saved"
    /\ phase' = "Naming enabled"
    /\ optedIn' = TRUE
Skip == /\ phase = "Naming disabled"
    /\ GuardPresent
    /\ phase' = "No lookup"
    /\ UNCHANGED optedIn
Leak == /\ phase = "Naming disabled"
    /\ ~GuardPresent
    /\ phase' = "Calendar queried"
    /\ UNCHANGED optedIn
Denied == /\ phase = "Naming enabled"
    /\ phase' = "No lookup"
    /\ UNCHANGED optedIn
Granted == /\ phase = "Naming enabled"
    /\ phase' = "Calendar queried"
    /\ UNCHANGED optedIn
Match == /\ phase = "Calendar queried"
    /\ phase' = "Event name"
    /\ UNCHANGED optedIn
Miss == /\ phase = "Calendar queried"
    /\ phase' = "No match"
    /\ UNCHANGED optedIn
Done == phase \in {"Event name", "No lookup", "No match"} /\ UNCHANGED vars

Next == Off
     \/ On
     \/ Skip
     \/ Leak
     \/ Denied
     \/ Granted
     \/ Match
     \/ Miss
     \/ Done
CalendarSafety == phase = "Calendar queried" => optedIn
====
