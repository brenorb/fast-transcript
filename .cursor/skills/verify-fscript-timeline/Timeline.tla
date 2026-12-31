---- MODULE Timeline ----
\* src/transcript/timeline.rs — Record::revise_after, apply
\* One stable record ID, fixed audio bounds and one later committed revision. Revision counters fit. This excludes speaker accuracy and draft deletion.
CONSTANT GuardPresent
VARIABLES phase, rewritten
vars == <<phase, rewritten>>
Init == phase = "Draft" /\ rewritten = FALSE

Seal == /\ phase = "Draft"
    /\ phase' = "Committed"
    /\ UNCHANGED rewritten
Rename == /\ phase = "Committed"
    /\ phase' = "Revision accepted"
    /\ UNCHANGED rewritten
Edit == /\ phase = "Committed"
    /\ phase' = "Different words"
    /\ rewritten' = TRUE
Reject == /\ phase = "Different words"
    /\ GuardPresent
    /\ phase' = "Rejected"
    /\ UNCHANGED rewritten
Rewrite == /\ phase = "Different words"
    /\ ~GuardPresent
    /\ phase' = "Revision accepted"
    /\ UNCHANGED rewritten
Done == phase \in {"Rejected", "Revision accepted"} /\ UNCHANGED vars

Next == Seal
     \/ Rename
     \/ Edit
     \/ Reject
     \/ Rewrite
     \/ Done
TimelineSafety == phase = "Revision accepted" => ~rewritten
====
