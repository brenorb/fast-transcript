---- MODULE Paste ----
\* DictationPaste.deliver copies once. The pending task can be cancelled or
\* lose focus while paste(ifUnchanged:) waits for modifier release.
CONSTANT GuardPresent
VARIABLES phase, replaced, focused, permitted, held
vars == <<phase, replaced, focused, permitted, held>>
Init == /\ phase = "Copied"
        /\ replaced = FALSE /\ focused = TRUE
        /\ permitted \in BOOLEAN /\ held \in BOOLEAN
Pending == phase = "Copied"
Replace == /\ Pending /\ ~replaced /\ replaced' = TRUE
           /\ UNCHANGED <<phase, focused, permitted, held>>
SwitchApp == /\ Pending /\ focused /\ focused' = FALSE
             /\ UNCHANGED <<phase, replaced, permitted, held>>
Release == /\ Pending /\ held /\ held' = FALSE
           /\ UNCHANGED <<phase, replaced, focused, permitted>>
ChangeAccess == /\ Pending /\ permitted' = ~permitted
                /\ UNCHANGED <<phase, replaced, focused, held>>
Cancel == /\ Pending /\ phase' = "Copy only"
          /\ UNCHANGED <<replaced, focused, permitted, held>>
Timeout == /\ Pending /\ held /\ phase' = "Copy only"
           /\ UNCHANGED <<replaced, focused, permitted, held>>
\* Capture external values at the final decision. No claim about later OS delivery.
Check == /\ Pending /\ ~held
         /\ phase' = IF focused /\ permitted /\ (~GuardPresent \/ ~replaced)
                      THEN "Paste requested" ELSE "Copy only"
         /\ UNCHANGED <<replaced, focused, permitted, held>>
Done == ~Pending /\ UNCHANGED vars
Next == Replace \/ SwitchApp \/ Release \/ ChangeAccess \/ Cancel \/ Timeout \/ Check \/ Done
PasteSafety == phase = "Paste requested" => ~replaced /\ focused /\ permitted /\ ~held
====
