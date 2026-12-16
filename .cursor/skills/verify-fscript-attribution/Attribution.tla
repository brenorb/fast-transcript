---- MODULE Attribution ----
\* src/meetings/attribution.rs — regions
\* One elementary audio interval with zero, one or two distinct identities. Excludes boundary rounding and later stitching of silent gaps.
CONSTANT GuardPresent
VARIABLES phase, overlap
vars == <<phase, overlap>>
Init == phase = "Audio interval" /\ overlap = FALSE

Single == /\ phase = "Audio interval"
    /\ phase' = "Speaker assigned"
    /\ UNCHANGED overlap
Quiet == /\ phase = "Audio interval"
    /\ phase' = "Unassigned"
    /\ UNCHANGED overlap
Two == /\ phase = "Audio interval"
    /\ phase' = "Overlapping voices"
    /\ overlap' = TRUE
Unknown == /\ phase = "Overlapping voices"
    /\ GuardPresent
    /\ phase' = "Unassigned"
    /\ UNCHANGED overlap
Guess == /\ phase = "Overlapping voices"
    /\ ~GuardPresent
    /\ phase' = "Speaker assigned"
    /\ UNCHANGED overlap
Done == phase \in {"Speaker assigned", "Unassigned"} /\ UNCHANGED vars

Next == Single
     \/ Quiet
     \/ Two
     \/ Unknown
     \/ Guess
     \/ Done
AttributionSafety == phase = "Speaker assigned" => ~overlap
====
