---- MODULE Storage ----
\* src/meeting_store.rs — Writer::checkpoint, Writer::finish
\* One writer with exclusive ownership. Checkpoint success includes syncing two tracks and their manifest. A later manifest write can succeed after a transient error. No filesystem crash guarantees.
CONSTANT GuardPresent
VARIABLES phase, checkpointed
vars == <<phase, checkpointed>>
Init == phase = "Recording" /\ checkpointed = FALSE

First == /\ phase = "Recording"
    /\ phase' = "Microphone synced"
    /\ UNCHANGED checkpointed
Second == /\ phase = "Microphone synced"
    /\ phase' = "Both tracks synced"
    /\ UNCHANGED checkpointed
Persist == /\ phase = "Both tracks synced"
    /\ phase' = "Checkpoint saved"
    /\ checkpointed' = TRUE
Failure == /\ phase = "Both tracks synced"
    /\ phase' = "Checkpoint failed"
    /\ UNCHANGED checkpointed
Abort == /\ phase = "Checkpoint failed"
    /\ GuardPresent
    /\ phase' = "Recovery needed"
    /\ UNCHANGED checkpointed
Ignore == /\ phase = "Checkpoint failed"
    /\ ~GuardPresent
    /\ phase' = "Closing"
    /\ UNCHANGED checkpointed
Stop == /\ phase = "Checkpoint saved"
    /\ phase' = "Closing"
    /\ UNCHANGED checkpointed
Save == /\ phase = "Closing"
    /\ phase' = "Stopped on disk"
    /\ UNCHANGED checkpointed
Error == /\ phase = "Closing"
    /\ phase' = "Recovery needed"
    /\ UNCHANGED checkpointed
Done == phase \in {"Recovery needed", "Stopped on disk"} /\ UNCHANGED vars

Next == First
     \/ Second
     \/ Persist
     \/ Failure
     \/ Abort
     \/ Ignore
     \/ Stop
     \/ Save
     \/ Error
     \/ Done
StorageSafety == phase = "Stopped on disk" => checkpointed
====
