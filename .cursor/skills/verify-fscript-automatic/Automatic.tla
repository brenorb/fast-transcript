---- MODULE Automatic ----
\* Policy::observe handles activity edges and clears suppression only on
\* complete absence. Episode identifiers are abstracted to current vs stale.
CONSTANT GuardPresent
VARIABLES active, consumed, suppressed, accepted
vars == <<active, consumed, suppressed, accepted>>
Init == /\ active = FALSE /\ consumed = FALSE /\ suppressed = FALSE /\ accepted = FALSE
Offered == active /\ (~GuardPresent \/ ~consumed) /\ ~suppressed
Observe == /\ ~active /\ active' = TRUE /\ consumed' = FALSE /\ accepted' = FALSE
           /\ UNCHANGED suppressed
Unknown == /\ active /\ active' = FALSE /\ UNCHANGED <<consumed, suppressed, accepted>>
Absent == /\ active' = FALSE /\ suppressed' = FALSE /\ UNCHANGED <<consumed, accepted>>
Accept == /\ Offered /\ consumed' = TRUE /\ accepted' = TRUE
          /\ UNCHANGED <<active, suppressed>>
Suppress == /\ suppressed' = TRUE /\ consumed' = TRUE /\ UNCHANGED <<active, accepted>>
Repeat == UNCHANGED vars
Next == Observe \/ Unknown \/ Absent \/ Accept \/ Suppress \/ Repeat
AutomaticSafety == accepted => ~Offered
====
