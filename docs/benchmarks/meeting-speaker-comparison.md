# Meeting speaker separation on a dual-track call

On an Apple M5 Max, I compared the first 480 seconds of one local call
with at least three reported speakers. No reference annotations were available.
The comparison measures how the models partition speech. Counts alone cannot
establish diarization error rate or correct identity.

## Results

Each cell lists seconds per anonymous speaker, longest first. Labels are local
to each run. The last two columns count labels with any speech between 343 and
456 seconds, the interval where the live app displayed one label.

| FluidAudio mode | Mixed tracks (s) | System only (s) | Mixed interval | System interval |
|---|---|---|---:|---:|
| LS-EEND DIHARD III, current model | 347.5, 1.6 | 345.5, 0.7 | 1 | 1 |
| LS-EEND AMI | 399.1 | 410.2, 9.8 | 1 | 1 |
| Pyannote segmentation + WeSpeaker, streaming | 338.2, 34.7, 7.6, 2.6, 2.4 | 298.6, 59.7, 17.5, 1.4 | 3 | 3 |
| Offline clustering (VBx) | 285.0, 86.6 | 265.1, 99.5, 18.4 | 2 | 2 |
| Offline with minimum 3 requested | 285.0, 86.6 | 265.1, 99.5, 18.4 | 2 | 2 |

On system audio the offline and streaming pipelines agreed on four changes
near 371, 386, 402 and 446 seconds. Both placed a third voice around 247–271
seconds, sharing 17.05 seconds of a combined 18.81 seconds on a 10 ms grid.
The streaming pipeline also produced a 1.4 second fourth label. The two
pipelines share components, so their agreement is supporting evidence only.

## Decision

Trial offline clustering on the system track after capture. Preserve local
microphone speech separately and reconcile playback leakage before assigning
local turns. Replacing the mixed signal with system audio alone would omit the
local participant. Keep live labels provisional until an annotated comparison
covers local speech, remote speech, interruptions and overlap. Measure missed
speech, false alarms and speaker confusion, plus finalization delay, before
changing defaults. A post-processing pass must preserve the captured channels.

## Reproduction

Use FluidAudio CLI revision 6ef369d with default settings in fresh processes.
Prepare mono WAV files from synchronized 16 kHz signed 16-bit PCM. Copy system
samples directly and use floor((mic + system) / 2) in widened arithmetic for
the mix. For each input run the following locally.

```sh
fluidaudiocli lseend "$wav" --variant dihard3 --output dihard.json
fluidaudiocli lseend "$wav" --variant ami --output ami.json
fluidaudiocli process "$wav" --mode streaming --output streaming.json
fluidaudiocli process "$wav" --mode offline --output offline.json
fluidaudiocli process "$wav" --mode offline --min-speakers 3 --output minimum.json
```

Sum each segment's duration clipped to the evaluation window by speakerId
or speaker. Use the actual segments because the streaming summary reported
zero speakers even when labeled segments were present. Overlaps can count
toward multiple labels. These are file replays, with no timing claims about
live capture. The live worker separately reproduced one label in the reported
interval. Keep the recording, embeddings and output JSON private.

## Cross-channel reading regression

Re-exporting the same timeline with 8b9768a and 95d8b9a left the raw segments
and timeline identical. Among reading cues starting in the first 480 seconds,
pairs sharing more than 400 ms fell from 29 to 12. For starts in [343, 456)
the count went from six to zero. Compute overlap as the earlier end minus
the later start. This is a screening metric, since real interruptions can
overlap too. Synthetic tests separately check retention of distinct local
speech, different known identities, one-word replies and later repetitions.

## Integrated pipeline validation

On the same M5 Max, replayed local copies through `meeting transcribe` with
Parakeet Ultra and the native system-only worker. The first sample is the call
above. The other two are different saved meetings. All completed with offline
VBx and all returned remote labels appeared in the conversation.

| Sample | Audio duration | Remote clusters | Overlapping pairs before / after cross-turn echo filtering |
|---|---:|---:|---:|
| Reported call | 480 s | 3 | 40 / 20 |
| Second call | 120 s | 2 | 12 / 3 |
| Third call | 120 s | 4 | 14 / 8 |

This comparison holds the new recognition timeline fixed across both readings.
It uses the same 400 ms overlap screen as above. Different recognition windows
make the older mixed-channel counts unsuitable as a direct baseline. The new
filter checks local cues against concatenated system cues when two or more
overlap. At least 85% of the local words must match in order. This preserves
remote turns that a single long microphone echo would otherwise combine.

The worker separately passed a 28 s public two-voice return test, including
279/280 matching sampled points across packet sizes. Repeating that audio for
84 s exercised the transition to embedding windows and full offline replacement.
