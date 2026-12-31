---- MODULE Capture ----
EXTENDS Naturals
CONSTANT GuardPresent
VARIABLES cutoff, first, microphone, system
vars == <<cutoff, first, microphone, system>>
Init == cutoff = 0 /\ first = 0 /\ microphone = 0 /\ system = 0
\* Stop::request linearizes at the atomic compare_exchange. Zero means unset.
First == /\ cutoff = 0
         /\ cutoff' \in {1, 2}
         /\ first' = cutoff'
         /\ UNCHANGED <<microphone, system>>
Second == /\ cutoff # 0 /\ cutoff = first
          /\ cutoff' = IF GuardPresent THEN cutoff ELSE 3 - first
          /\ UNCHANGED <<first, microphone, system>>
\* Stop::frames reads one atomic value. Values stand for distinct frame cutoffs.
ReadMic == /\ cutoff # 0 /\ microphone = 0 /\ microphone' = cutoff
           /\ UNCHANGED <<cutoff, first, system>>
ReadSystem == /\ cutoff # 0 /\ system = 0 /\ system' = cutoff
              /\ UNCHANGED <<cutoff, first, microphone>>
Done == microphone # 0 /\ system # 0 /\ UNCHANGED vars
Next == First \/ Second \/ ReadMic \/ ReadSystem \/ Done
CaptureSafety == cutoff = first /\ microphone \in {0, first} /\ system \in {0, first}
====
