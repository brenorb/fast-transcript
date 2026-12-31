---- MODULE Observer ----
\* scripts/meeting_observer.py — MeetingObserver.consume
\* Two deliveries of the same update. The invariant concerns attempting to apply the edit before revision validation.
CONSTANT GuardPresent
VARIABLES phase, repeat
vars == <<phase, repeat>>
Init == phase = "Waiting" /\ repeat = FALSE

Update == /\ phase = "Waiting"
    /\ phase' = "Applying edit"
    /\ UNCHANGED repeat
Apply == /\ phase = "Applying edit"
    /\ phase' = "Displayed"
    /\ UNCHANGED repeat
Duplicate == /\ phase = "Displayed"
    /\ phase' = "Repeated event"
    /\ repeat' = TRUE
Ignore == /\ phase = "Repeated event"
    /\ GuardPresent
    /\ phase' = "Ignored"
    /\ UNCHANGED repeat
Repeat == /\ phase = "Repeated event"
    /\ ~GuardPresent
    /\ phase' = "Applying edit"
    /\ UNCHANGED repeat
Done == phase \in {"Ignored"} /\ UNCHANGED vars

Next == Update
     \/ Apply
     \/ Duplicate
     \/ Ignore
     \/ Repeat
     \/ Done
ObserverSafety == phase = "Applying edit" => ~repeat
====
