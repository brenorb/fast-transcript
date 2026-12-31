---- MODULE Packaging ----
\* scripts/package_macos_app.py — notarize
\* One completed submission with an ID, accepted or rejected. No network, signing or distribution side effects.
CONSTANT GuardPresent
VARIABLES phase, accepted
vars == <<phase, accepted>>
Init == phase = "Submitting" /\ accepted = FALSE

Accept == /\ phase = "Submitting"
    /\ phase' = "Receipt received"
    /\ accepted' = TRUE
Deny == /\ phase = "Submitting"
    /\ phase' = "Rejected receipt"
    /\ UNCHANGED accepted
Proceed == /\ phase = "Receipt received"
    /\ phase' = "Stapling"
    /\ UNCHANGED accepted
Reject == /\ phase = "Rejected receipt"
    /\ GuardPresent
    /\ phase' = "Stopped"
    /\ UNCHANGED accepted
Ignore == /\ phase = "Rejected receipt"
    /\ ~GuardPresent
    /\ phase' = "Stapling"
    /\ UNCHANGED accepted
Validate == /\ phase = "Stapling"
    /\ phase' = "Validated"
    /\ UNCHANGED accepted
Done == phase \in {"Stopped", "Validated"} /\ UNCHANGED vars

Next == Accept
     \/ Deny
     \/ Proceed
     \/ Reject
     \/ Ignore
     \/ Validate
     \/ Done
PackagingSafety == phase = "Stapling" => accepted
====
