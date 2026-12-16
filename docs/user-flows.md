# User flows

[All checks](state-machines.md) · [Three reproduced failure paths](verification-findings.md)

These are projections of reachable states in the checked models. A label may
combine multiple internal states. Arrows that stay within a label are omitted,
including terminal stutters, repeated updates, permission changes and redundant
samples. The linked skill explains what each chart assumes. A diagram ending
at a handoff makes no claim about the receiving system.

## Rebuild a diagram

Use the same Java and TLC settings as in the [runner instructions](state-machines.md#run-locally).
Set `PSTACK_STATECHART` to the pstack statechart executable. Choose any
source-bound skill folder. This example generates a fresh directory per run.

```sh
skill=.cursor/skills/verify-fscript-paste
scratch=$(mktemp -d)
cp "$skill"/*.tla "$skill"/*.cfg "$skill"/view.mjs "$scratch/"
(
  cd "$scratch"
  spec=$(echo *.tla)
  "$PSTACK_STATECHART" "$spec" --config "${spec%.tla}.cfg" --view view.mjs --out result
)
```

Use Pele 1.9.0 per pstack's rendering reference to produce the SVG from
`result/chart.mmd`. The following paths correspond to common tasks.


## Launch a single desktop owner

[lease skill](../.cursor/skills/verify-fscript-lease/SKILL.md) · Two instances must not both obtain the desktop lease. Otherwise two helpers may respond to a single shortcut.

[SVG](statecharts/flows/Lease.svg) · [Mermaid source](statecharts/flows/Lease.mmd)

TLC reached 4 states and 5 steps. The chart draws 4 states and 3 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
LeaseSafety, NoDeadlock

```mermaid
---
title: "Launch a single desktop owner"
---
stateDiagram-v2
  s0: Launching
  s1: Lease granted
  s2: Other instance running
  s3: Already open
  [*] --> s0
  s0 --> s1: obtain the free lock
  s0 --> s2: another instance holds the lock
  s2 --> s3: lock is busy
```

## Resolve app startup once

[startup skill](../.cursor/skills/verify-fscript-startup/SKILL.md) · A secondary startup decision must stay secondary. Changing it can give different windows conflicting ownership.

[SVG](statecharts/flows/Startup.svg) · [Mermaid source](statecharts/flows/Startup.mmd)

TLC reached 3 states and 4 steps. The chart draws 3 states and 2 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
StartupSafety, NoDeadlock

```mermaid
---
title: "Resolve app startup once"
---
stateDiagram-v2
  s0: Waiting
  s1: Primary
  s2: Secondary
  [*] --> s0
  s0 --> s1: this app owns the lease
  s0 --> s2: another instance owns the lease
```

## Open media while the app starts

[bootstrap skill](../.cursor/skills/verify-fscript-bootstrap/SKILL.md) · Pending media must wait for a usable installation. A failed bootstrap must not dispatch a job against missing tools.

[SVG](statecharts/flows/Bootstrap.svg) · [Mermaid source](statecharts/flows/Bootstrap.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
BootstrapSafety, NoDeadlock

```mermaid
---
title: "Open media while the app starts"
---
stateDiagram-v2
  s0: Opening app
  s1: Media queued
  s2: Setup failed
  s3: Start scheduled
  s4: Waiting for retry
  [*] --> s0
  s0 --> s1: open a file before setup finishes
  s1 --> s2: helper check fails
  s1 --> s3: finish setup and schedule the job
  s2 --> s4: retain pending input
```

## Keep dictation separate from a meeting

[workspace skill](../.cursor/skills/verify-fscript-workspace/SKILL.md) · A late clip must not be delivered during an active meeting. Otherwise it may overwrite the clipboard while the user records.

[SVG](statecharts/flows/Workspace.svg) · [Mermaid source](statecharts/flows/Workspace.mmd)

TLC reached 4 states and 5 steps. The chart draws 4 states and 3 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
WorkspaceSafety, NoDeadlock

```mermaid
---
title: "Keep dictation separate from a meeting"
---
stateDiagram-v2
  s0: Clip processing
  s1: Dictation delivered
  s2: Meeting active
  s3: Clip ignored
  [*] --> s0
  s0 --> s1: clip arrives while idle
  s0 --> s2: start a meeting before callback
  s2 --> s3: discard late clip
```

## Cancel while the helper launches

[process skill](../.cursor/skills/verify-fscript-process/SKILL.md) · A cancellation before PID registration must still request termination. Otherwise a helper can continue processing after cancellation.

[SVG](statecharts/flows/Process.svg) · [Mermaid source](statecharts/flows/Process.mmd)

TLC reached 6 states and 8 steps. The chart draws 5 states and 6 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
ProcessSafety, NoDeadlock

```mermaid
---
title: "Cancel while the helper launches"
---
stateDiagram-v2
  s0: Launching
  s1: Running without signal
  s2: Cancellation pending
  s3: Exited
  s4: Termination requested
  [*] --> s0
  s0 --> s1: register the PID
  s0 --> s2: cancel before the PID is registered
  s1 --> s3: helper finishes
  s1 --> s4: cancel a running helper
  s2 --> s4: register PID and send termination
  s4 --> s3: observe worker exit
```

## Stop a supervised recording

[supervisor skill](../.cursor/skills/verify-fscript-supervisor/SKILL.md) · The first interrupt must allow a recording to finish. Immediate termination risks losing the final transcript.

[SVG](statecharts/flows/Supervisor.svg) · [Mermaid source](statecharts/flows/Supervisor.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
SupervisorSafety, NoDeadlock

```mermaid
---
title: "Stop a supervised recording"
---
stateDiagram-v2
  s0: Recording
  s1: Stop requested
  s2: Finishing
  s3: Completed
  s4: Forced cancellation
  [*] --> s0
  s0 --> s1: press Control C once
  s1 --> s2: allow the worker to finish
  s2 --> s3: worker finishes
  s2 --> s4: press Control C again
```

## Filter repeated shortcut events

[shortcut skill](../.cursor/skills/verify-fscript-shortcut/SKILL.md) · Holding a key must not enqueue another press. Duplicate edges can start extra clips.

[SVG](statecharts/flows/Shortcut.svg) · [Mermaid source](statecharts/flows/Shortcut.mmd)

TLC reached 5 states and 5 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 1 steps that stay in one chart state.

**Rules that hold**
ShortcutSafety, NoDeadlock

```mermaid
---
title: "Filter repeated shortcut events"
---
stateDiagram-v2
  s0: Key up
  s1: Press queued
  s2: Key held
  s3: Waiting for release
  s4: Released
  [*] --> s0
  s0 --> s1: press shortcut
  s1 --> s2: receive a repeated press
  s2 --> s3: ignore repeated edge
  s3 --> s4: release the shortcut
```

## Hold to dictate

[dictation skill](../.cursor/skills/verify-fscript-dictation/SKILL.md) · Releasing during preparation must not start a clip later. A late start can record unintended speech.

[SVG](statecharts/flows/Dictation.svg) · [Mermaid source](statecharts/flows/Dictation.mmd)

TLC reached 10 states and 13 steps. The chart draws 9 states and 10 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
DictationSafety, NoDeadlock

```mermaid
---
title: "Hold to dictate"
---
stateDiagram-v2
  s0: Idle
  s1: Preparing dictation
  s2: Starting microphone
  s3: Unavailable
  s4: Released while loading
  s5: Listening
  s6: Stop pending
  s7: Ready for next clip
  s8: Transcribing
  [*] --> s0
  s0 --> s1: hold the shortcut
  s1 --> s2: worker becomes ready
  s1 --> s3: deny microphone access
  s1 --> s4: release before the worker is ready
  s2 --> s5: microphone opens
  s2 --> s6: release before microphone opens
  s4 --> s7: worker becomes ready
  s5 --> s8: release the shortcut
  s6 --> s8: microphone opens and stops
  s8 --> s7: receive the result
```

## Protect an active microphone clip

[recorder skill](../.cursor/skills/verify-fscript-recorder/SKILL.md) · A second start cannot replace the active clip. Otherwise the first clip may be lost.

[SVG](statecharts/flows/Recorder.svg) · [Mermaid source](statecharts/flows/Recorder.mmd)

TLC reached 8 states and 10 steps. The chart draws 8 states and 7 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
RecorderSafety, NoDeadlock

```mermaid
---
title: "Protect an active microphone clip"
---
stateDiagram-v2
  s0: Idle
  s1: New capture attempted
  s2: Recording
  s3: Cancelled
  s4: Processing
  s5: Duplicate start
  s6: Result ready
  s7: Original retained
  [*] --> s0
  s0 --> s1: send start
  s1 --> s2: microphone opens
  s2 --> s3: discard the active clip
  s2 --> s4: send stop
  s2 --> s5: send another start
  s4 --> s6: finish transcription
  s5 --> s7: report a nonfatal error
```

## Match each clip to its result

[recording-stream skill](../.cursor/skills/verify-fscript-recording-stream/SKILL.md) · Only the processing clip can receive its result. A mismatched session can paste words from another clip.

[SVG](statecharts/flows/RecordingStream.svg) · [Mermaid source](statecharts/flows/RecordingStream.mmd)

TLC reached 7 states and 8 steps. The chart draws 7 states and 6 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
RecordingStreamSafety, NoDeadlock

```mermaid
---
title: "Match each clip to its result"
---
stateDiagram-v2
  s0: Loading
  s1: Idle
  s2: Recording
  s3: Processing
  s4: Result accepted
  s5: Other result
  s6: Rejected
  [*] --> s0
  s0 --> s1: worker is ready
  s1 --> s2: start first clip
  s2 --> s3: stop the clip
  s3 --> s4: receive its result
  s3 --> s5: receive another clip result
  s5 --> s6: reject inactive ID
```

## Check Accessibility without prompting

[access skill](../.cursor/skills/verify-fscript-access/SKILL.md) · A passive permission check must not open a prompt. Repeated prompts interrupt dictation.

[SVG](statecharts/flows/Access.svg) · [Mermaid source](statecharts/flows/Access.mmd)

TLC reached 7 states and 10 steps. The chart draws 5 states and 6 arrows.
The chart does not draw 4 steps that stay in one chart state.

**Rules that hold**
AccessSafety, NoDeadlock

```mermaid
---
title: "Check Accessibility without prompting"
---
stateDiagram-v2
  s0: Checking access
  s1: Allowed
  s2: Status only
  s3: Prompt requested
  s4: Denied
  [*] --> s0
  s0 --> s1: access is already available
  s0 --> s2: read denied status
  s0 --> s3: explicitly request missing access
  s2 --> s4: return current status
  s3 --> s1: recheck shows access
  s3 --> s4: recheck still denies access
```

## Paste into the original app

[paste skill](../.cursor/skills/verify-fscript-paste/SKILL.md) · Only the copied revision may pass the final paste check. Otherwise a different clipboard item can be pasted into the meeting chat.

[SVG](statecharts/flows/Paste.svg) · [Mermaid source](statecharts/flows/Paste.mmd)

TLC reached 33 states and 89 steps. The chart draws 6 states and 11 arrows.
The chart does not draw 43 steps that stay in one chart state.

**Rules that hold**
PasteSafety, NoDeadlock

```mermaid
---
title: "Paste into the original app"
---
stateDiagram-v2
  s0: Ready to check
  s1: Waiting for keys
  s2: Different app active
  s3: Copy only
  s4: Clipboard replaced
  s5: Paste requested
  [*] --> s0
  [*] --> s1
  s0 --> s2: switch apps
  s0 --> s3: cancel the pending paste or recheck fails
  s0 --> s4: copy another item
  s1 --> s0: release shortcut
  s1 --> s2: switch apps
  s1 --> s3: cancel the pending paste or wait expires
  s1 --> s4: copy another item
  s0 --> s5: request paste
  s2 --> s3: cancel the pending paste or recheck fails or wait expires
  s2 --> s4: copy another item
  s4 --> s3: cancel the pending paste or recheck fails or wait expires
```

## Confirm a call before offering it

[calls skill](../.cursor/skills/verify-fscript-calls/SKILL.md) · A new call requires sustained input and output. A transient audio request can otherwise trigger recording.

[SVG](statecharts/flows/Calls.svg) · [Mermaid source](statecharts/flows/Calls.mmd)

TLC reached 3 states and 5 steps. The chart draws 3 states and 3 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
CallsSafety, NoDeadlock

```mermaid
---
title: "Confirm a call before offering it"
---
stateDiagram-v2
  s0: Quiet
  s1: Candidate
  s2: Call active
  [*] --> s0
  s0 --> s1: observe input and output
  s1 --> s0: lose continuity
  s1 --> s2: reach confirmation time
```

## Accept a call once

[automatic skill](../.cursor/skills/verify-fscript-automatic/SKILL.md) · An accepted continuous episode cannot be offered again. Duplicate offers can restart a stopped recording.

[SVG](statecharts/flows/Automatic.svg) · [Mermaid source](statecharts/flows/Automatic.mmd)

TLC reached 11 states and 45 steps. The chart draws 4 states and 8 arrows.
The chart does not draw 26 steps that stay in one chart state.

**Rules that hold**
AutomaticSafety, NoDeadlock

```mermaid
---
title: "Accept a call once"
---
stateDiagram-v2
  s0: Waiting for call
  s1: Offer available
  s2: Recording suppressed
  s3: Episode consumed
  [*] --> s0
  s0 --> s1: confirm a new call
  s0 --> s2: suppress capture
  s1 --> s0: confirm all input ended or no confirmed app but input remains
  s1 --> s2: suppress capture
  s1 --> s3: accept the offer
  s2 --> s0: confirm all input ended
  s3 --> s0: confirm all input ended or no confirmed app but input remains
  s3 --> s2: suppress capture
```

## Stop automatic recording during admission

[admission skill](../.cursor/skills/verify-fscript-admission/SKILL.md) · A pending stop must block acceptance after reservation. An obsolete reply could start unwanted recording.

[SVG](statecharts/flows/Admission.svg) · [Mermaid source](statecharts/flows/Admission.mmd)

TLC reached 6 states and 8 steps. The chart draws 5 states and 5 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
AdmissionSafety, NoDeadlock

```mermaid
---
title: "Stop automatic recording during admission"
---
stateDiagram-v2
  s0: Watching
  s1: Reserving workspace
  s2: Accept sent
  s3: Released
  s4: Stop requested
  [*] --> s0
  s0 --> s1: receive an offer
  s1 --> s2: workspace grants access
  s1 --> s3: workspace is unavailable
  s1 --> s4: disable watching during reservation
  s4 --> s3: release the reservation
```

## Prevent overlapping automatic sessions

[watch-stream skill](../.cursor/skills/verify-fscript-watch-stream/SKILL.md) · A second accepted episode must not replace an unfinished meeting decoder. That would orphan the first transcript.

[SVG](statecharts/flows/WatchStream.svg) · [Mermaid source](statecharts/flows/WatchStream.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
WatchStreamSafety, NoDeadlock

```mermaid
---
title: "Prevent overlapping automatic sessions"
---
stateDiagram-v2
  s0: Watching
  s1: Session accepted
  s2: Session closed
  s3: Another acceptance
  s4: Rejected
  [*] --> s0
  s0 --> s1: accept one episode
  s1 --> s2: finish the episode
  s1 --> s3: accept another before exit
  s3 --> s4: reject overlapping episodes
```

## Start and stop a meeting

[meeting skill](../.cursor/skills/verify-fscript-meeting/SKILL.md) · A stop before readiness must prevent the start command. Ignoring it opens capture after the user stopped.

[SVG](statecharts/flows/Meeting.svg) · [Mermaid source](statecharts/flows/Meeting.mmd)

TLC reached 11 states and 13 steps. The chart draws 11 states and 10 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
MeetingSafety, NoDeadlock

```mermaid
---
title: "Start and stop a meeting"
---
stateDiagram-v2
  s0: Idle
  s1: Preparing
  s2: Start requested
  s3: Stopped before ready
  s4: No recording
  s5: Recording
  s6: Finishing
  s7: Audio saved
  s8: Transcript ready
  s9: Failed
  s10: Meeting complete
  [*] --> s0
  s0 --> s1: choose Record meeting
  s1 --> s2: worker is ready
  s1 --> s3: press Stop before readiness
  s2 --> s5: audio starts
  s3 --> s4: worker becomes ready and is cancelled
  s5 --> s6: press Stop
  s6 --> s7: close the recording
  s7 --> s8: receive completion
  s8 --> s9: worker exits with an error
  s8 --> s10: worker exits successfully
```

## Finish only after saving audio

[meeting-stream skill](../.cursor/skills/verify-fscript-meeting-stream/SKILL.md) · Completion requires the saved or restored audio event. Premature success would advertise unrecoverable work.

[SVG](statecharts/flows/MeetingStream.svg) · [Mermaid source](statecharts/flows/MeetingStream.mmd)

TLC reached 7 states and 10 steps. The chart draws 7 states and 7 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
MeetingStreamSafety, NoDeadlock

```mermaid
---
title: "Finish only after saving audio"
---
stateDiagram-v2
  s0: Session started
  s1: Audio available
  s2: Model ready
  s3: Both ready
  s4: Rejected
  s5: Completed
  s6: Recognition failed
  [*] --> s0
  s0 --> s1: save or restore the audio
  s0 --> s2: load the model
  s1 --> s3: load the model
  s2 --> s3: save or restore the audio
  s2 --> s4: receive completion before saved audio
  s3 --> s5: receive the result
  s3 --> s6: recognition fails
```

## Use calendar names with permission

[calendar skill](../.cursor/skills/verify-fscript-calendar/SKILL.md) · Disabling calendar naming must prevent an automatic calendar read. An unwanted query exposes event information.

[SVG](statecharts/flows/Calendar.svg) · [Mermaid source](statecharts/flows/Calendar.mmd)

TLC reached 8 states and 11 steps. The chart draws 7 states and 7 arrows.
The chart does not draw 4 steps that stay in one chart state.

**Rules that hold**
CalendarSafety, NoDeadlock

```mermaid
---
title: "Use calendar names with permission"
---
stateDiagram-v2
  s0: Meeting saved
  s1: Naming disabled
  s2: Naming enabled
  s3: No lookup
  s4: Calendar queried
  s5: Event name
  s6: No match
  [*] --> s0
  s0 --> s1: preference is off
  s0 --> s2: preference is on
  s1 --> s3: keep the recording name
  s2 --> s4: full calendar access is available
  s2 --> s3: calendar permission is absent
  s4 --> s5: find a matching event
  s4 --> s6: keep the default name
```

## Share a single recording cutoff

[capture skill](../.cursor/skills/verify-fscript-capture/SKILL.md) · The first successful stop request fixes both track cutoffs. Replacing it could give the microphone and system track different lengths.

[SVG](statecharts/flows/Capture.svg) · [Mermaid source](statecharts/flows/Capture.mmd)

TLC reached 9 states and 20 steps. The chart draws 5 states and 5 arrows.
The chart does not draw 10 steps that stay in one chart state.

**Rules that hold**
CaptureSafety, NoDeadlock

```mermaid
---
title: "Share one stop time across both tracks"
---
stateDiagram-v2
  s0: Recording
  s1: Stop time fixed
  s2: System audio stopped
  s3: Microphone stopped
  s4: Both tracks aligned
  [*] --> s0
  s0 --> s1: request stop
  s1 --> s2: read system cutoff
  s1 --> s3: read microphone cutoff
  s2 --> s4: read microphone cutoff
  s3 --> s4: read system cutoff
```

## Align device time

[clock skill](../.cursor/skills/verify-fscript-clock/SKILL.md) · A large backward time jump must interrupt capture. Overlapping clock epochs can corrupt timing.

[SVG](statecharts/flows/Clock.svg) · [Mermaid source](statecharts/flows/Clock.mmd)

TLC reached 5 states and 7 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
ClockSafety, NoDeadlock

```mermaid
---
title: "Align device time"
---
stateDiagram-v2
  s0: Clock running
  s1: New segment
  s2: Packet accepted
  s3: Backward jump
  s4: Interrupted
  [*] --> s0
  s0 --> s1: device time jumps forward
  s0 --> s2: timestamp is continuous
  s0 --> s3: device time jumps back
  s3 --> s4: report recoverable failure
```

## Finish a fragmented audio stream

[pcm skill](../.cursor/skills/verify-fscript-pcm/SKILL.md) · An unmatched byte cannot end a signed 16-bit sample stream successfully. Otherwise truncated audio appears complete.

[SVG](statecharts/flows/Pcm.svg) · [Mermaid source](statecharts/flows/Pcm.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
PcmSafety, NoDeadlock

```mermaid
---
title: "Finish a fragmented audio stream"
---
stateDiagram-v2
  s0: No pending byte
  s1: Half sample
  s2: Full sample
  s3: Truncated
  s4: Stream complete
  [*] --> s0
  s0 --> s1: receive one byte
  s1 --> s2: receive the next byte
  s1 --> s3: end with one pending byte
  s2 --> s4: end on a sample boundary
```

## Recover a meeting audio device

[routes skill](../.cursor/skills/verify-fscript-routes/SKILL.md) · Reconnection needs new recorded frames. A device that only repeats the last frame must not close an audio gap.

[SVG](statecharts/flows/Routes.svg) · [Mermaid source](statecharts/flows/Routes.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
RoutesSafety, NoDeadlock

```mermaid
---
title: "Recover a meeting audio device"
---
stateDiagram-v2
  s0: Recording
  s1: Gap noted
  s2: Boundary only
  s3: New audio
  s4: Reconnected
  [*] --> s0
  s0 --> s1: lose the device
  s1 --> s2: device returns without new audio
  s2 --> s3: append past both boundaries
  s3 --> s4: save the reconnection
```

## Close a durable recording

[storage skill](../.cursor/skills/verify-fscript-storage/SKILL.md) · A stopped manifest requires a successful checkpoint. Otherwise the app may treat incomplete audio as safely closed.

[SVG](statecharts/flows/Storage.svg) · [Mermaid source](statecharts/flows/Storage.mmd)

TLC reached 9 states and 11 steps. The chart draws 8 states and 8 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
StorageSafety, NoDeadlock

```mermaid
---
title: "Close a durable recording"
---
stateDiagram-v2
  s0: Recording
  s1: Microphone synced
  s2: Both tracks synced
  s3: Checkpoint failed
  s4: Checkpoint saved
  s5: Closing
  s6: Recovery needed
  s7: Stopped on disk
  [*] --> s0
  s0 --> s1: sync the first track
  s1 --> s2: sync the second track
  s2 --> s3: frame count write fails
  s2 --> s4: write frame counts
  s3 --> s6: report storage error
  s4 --> s5: mark the session stopped
  s5 --> s6: final write fails
  s5 --> s7: publish the manifest
```

## Recover an interrupted meeting

[recovery skill](../.cursor/skills/verify-fscript-recovery/SKILL.md) · Recovery must not rewrite a closed recording. Unnecessary repairs can alter saved audio and interruption status.

[SVG](statecharts/flows/Recovery.svg) · [Mermaid source](statecharts/flows/Recovery.mmd)

TLC reached 6 states and 8 steps. The chart draws 6 states and 6 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
RecoverySafety, NoDeadlock

```mermaid
---
title: "Recover an interrupted meeting"
---
stateDiagram-v2
  s0: Inspecting
  s1: Repair tracks
  s2: Already interrupted
  s3: Already stopped
  s4: Recovered as interrupted
  s5: Preserved
  [*] --> s0
  s0 --> s1: find an abandoned active recording
  s0 --> s2: read an interrupted manifest
  s0 --> s3: read a stopped manifest
  s1 --> s4: publish recovered frame counts
  s2 --> s5: return the existing manifest
  s3 --> s5: return the existing manifest
```

## Open the last meeting with speech

[history skill](../.cursor/skills/verify-fscript-history/SKILL.md) · A blank transcript must not displace the last readable meeting. Otherwise Open last meeting opens an empty document.

[SVG](statecharts/flows/History.svg) · [Mermaid source](statecharts/flows/History.mmd)

TLC reached 9 states and 13 steps. The chart draws 6 states and 6 arrows.
The chart does not draw 5 steps that stay in one chart state.

**Rules that hold**
HistorySafety, NoDeadlock

```mermaid
---
title: "Open the last meeting with speech"
---
stateDiagram-v2
  s0: Looking for a meeting
  s1: Newest opened
  s2: Try older meeting
  s3: No speech
  s4: No match
  s5: Older opened
  [*] --> s0
  s0 --> s1: newest has speech
  s0 --> s2: newest is interrupted or unreadable
  s0 --> s3: newest transcript is blank
  s2 --> s4: reach the end of history
  s2 --> s5: find a readable meeting
  s3 --> s2: skip empty transcript
```

## Close the speaker analysis stream

[speaker-protocol skill](../.cursor/skills/verify-fscript-speaker-protocol/SKILL.md) · The helper must reject audio after finish. Late samples would change the meaning of published speaker turns.

[SVG](statecharts/flows/SpeakerProtocol.svg) · [Mermaid source](statecharts/flows/SpeakerProtocol.mmd)

TLC reached 4 states and 4 steps. The chart draws 4 states and 3 arrows.
The chart does not draw 1 steps that stay in one chart state.

**Rules that hold**
SpeakerProtocolSafety, NoDeadlock

```mermaid
---
title: "Close the speaker analysis stream"
---
stateDiagram-v2
  s0: Ready
  s1: Audio accepted
  s2: Finished
  s3: Rejected
  [*] --> s0
  s0 --> s1: receive contiguous audio
  s1 --> s2: finish speaker analysis
  s2 --> s3: reject later audio
```

## Associate speaker replies with audio

[speaker-worker skill](../.cursor/skills/verify-fscript-speaker-worker/SKILL.md) · The speaker cursor must match the pending request. A stale response can assign voices to the wrong span.

[SVG](statecharts/flows/SpeakerWorker.svg) · [Mermaid source](statecharts/flows/SpeakerWorker.mmd)

TLC reached 6 states and 7 steps. The chart draws 6 states and 5 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
SpeakerWorkerSafety, NoDeadlock

```mermaid
---
title: "Associate speaker replies with audio"
---
stateDiagram-v2
  s0: Starting helper
  s1: Ready
  s2: Waiting for speaker turns
  s3: Update accepted
  s4: Stale response
  s5: Rejected
  [*] --> s0
  s0 --> s1: helper loads
  s1 --> s2: send a window of audio
  s2 --> s3: receive the matching cursor
  s2 --> s4: receive a different cursor
  s4 --> s5: report a protocol error
```

## Avoid assigning overlapping voices

[attribution skill](../.cursor/skills/verify-fscript-attribution/SKILL.md) · Two distinct active speakers must not get one confident label. A false label misattributes speech.

[SVG](statecharts/flows/Attribution.svg) · [Mermaid source](statecharts/flows/Attribution.mmd)

TLC reached 5 states and 7 steps. The chart draws 4 states and 4 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
AttributionSafety, NoDeadlock

```mermaid
---
title: "Avoid assigning overlapping voices"
---
stateDiagram-v2
  s0: Audio interval
  s1: Speaker assigned
  s2: Unassigned
  s3: Overlapping voices
  [*] --> s0
  s0 --> s1: one speaker is active
  s0 --> s2: no speaker is active
  s0 --> s3: two speakers overlap
  s3 --> s2: leave the interval unlabeled
```

## Commit speech only behind the stable boundary

[recognition skill](../.cursor/skills/verify-fscript-recognition/SKILL.md) · Non-silent spans cannot commit ahead of stable audio. Early commitment can freeze the wrong words.

[SVG](statecharts/flows/Recognition.svg) · [Mermaid source](statecharts/flows/Recognition.mmd)

TLC reached 4 states and 6 steps. The chart draws 4 states and 3 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
RecognitionSafety, NoDeadlock

```mermaid
---
title: "Commit speech only behind the stable boundary"
---
stateDiagram-v2
  s0: Span ready
  s1: Committed
  s2: Unstable speech
  s3: Draft retained
  [*] --> s0
  s0 --> s1: verify silence or reach stable audio
  s0 --> s2: speech extends beyond the stable boundary
  s2 --> s3: wait for more audio
```

## Keep committed recognition intact

[timeline skill](../.cursor/skills/verify-fscript-timeline/SKILL.md) · Speaker revisions must preserve committed words. Changing them silently alters previously settled speech.

[SVG](statecharts/flows/Timeline.svg) · [Mermaid source](statecharts/flows/Timeline.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
TimelineSafety, NoDeadlock

```mermaid
---
title: "Keep committed recognition intact"
---
stateDiagram-v2
  s0: Draft
  s1: Committed
  s2: Revision accepted
  s3: Different words
  s4: Rejected
  [*] --> s0
  s0 --> s1: finish the audio span
  s1 --> s2: change only the speaker
  s1 --> s3: propose different words
  s3 --> s4: preserve committed speech
```

## Apply a live transcript update

[reading-changes skill](../.cursor/skills/verify-fscript-reading-changes/SKILL.md) · A splice must target the displayed revision. Applying stale offsets can replace unrelated text.

[SVG](statecharts/flows/ReadingChanges.svg) · [Mermaid source](statecharts/flows/ReadingChanges.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
ReadingChangesSafety, NoDeadlock

```mermaid
---
title: "Apply a live transcript update"
---
stateDiagram-v2
  s0: Reading
  s1: Current base
  s2: Stale base
  s3: Rejected
  s4: Update applied
  [*] --> s0
  s0 --> s1: receive a matching change
  s0 --> s2: receive a delayed change
  s1 --> s4: replace the affected paragraphs
  s2 --> s3: preserve the displayed revision
```

## Replay meeting edits once

[observer skill](../.cursor/skills/verify-fscript-observer/SKILL.md) · An already observed sequence must not be replayed. A duplicate insert can falsify benchmark results.

[SVG](statecharts/flows/Observer.svg) · [Mermaid source](statecharts/flows/Observer.mmd)

TLC reached 5 states and 5 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 1 steps that stay in one chart state.

**Rules that hold**
ObserverSafety, NoDeadlock

```mermaid
---
title: "Replay meeting edits once"
---
stateDiagram-v2
  s0: Waiting
  s1: Applying edit
  s2: Displayed
  s3: Repeated event
  s4: Ignored
  [*] --> s0
  s0 --> s1: receive the next edit
  s1 --> s2: render the change
  s2 --> s3: receive the same sequence again
  s3 --> s4: skip the observed prefix
```

## Stabilize live words

[draft skill](../.cursor/skills/verify-fscript-draft/SKILL.md) · Reformatting alone cannot confirm a gray word. Otherwise an unconfirmed word appears final.

[SVG](statecharts/flows/Draft.svg) · [Mermaid source](statecharts/flows/Draft.mmd)

TLC reached 3 states and 5 steps. The chart draws 3 states and 2 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
DraftSafety, NoDeadlock

```mermaid
---
title: "Stabilize live words"
---
stateDiagram-v2
  s0: Waiting
  s1: Gray word
  s2: Word stable
  [*] --> s0
  s0 --> s1: recognize one word
  s1 --> s2: later audio confirms the word
```

## Coalesce live paragraph changes

[layout skill](../.cursor/skills/verify-fscript-layout/SKILL.md) · A second reflow cannot create another timer while a layout is pending. Competing timers can flush revisions at unexpected times.

[SVG](statecharts/flows/Layout.svg) · [Mermaid source](statecharts/flows/Layout.mmd)

TLC reached 4 states and 6 steps. The chart draws 4 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
LayoutSafety, NoDeadlock

```mermaid
---
title: "Coalesce live paragraph changes"
---
stateDiagram-v2
  s0: Reading
  s1: Timer created
  s2: Pending layout
  s3: Final transcript
  [*] --> s0
  s0 --> s1: speaker or paragraph changes
  s1 --> s2: schedule a delayed refresh
  s2 --> s0: deadline displays the newest text
  s2 --> s3: completion cancels the draft
```

## Read earlier speech while recording

[live-reader skill](../.cursor/skills/verify-fscript-live-reader/SKILL.md) · A queued follow must respect an upward gesture seen by the probe. Otherwise new words pull the reader away from earlier text.

[SVG](statecharts/flows/LiveReader.svg) · [Mermaid source](statecharts/flows/LiveReader.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 6 arrows.

**Rules that hold**
LiveReaderSafety, NoDeadlock

```mermaid
---
title: "Read earlier speech while recording"
---
stateDiagram-v2
  s0: Following speech
  s1: Follow queued
  s2: Follow executed
  s3: Scrolled up
  s4: Reading earlier text
  [*] --> s0
  s0 --> s1: receive more words
  s1 --> s2: no movement detected
  s1 --> s3: scroll up before the queued action
  s2 --> s0: reach the bottom
  s3 --> s4: detect the gesture
  s4 --> s0: return to the bottom
```

## Search a saved transcript

[saved-reader skill](../.cursor/skills/verify-fscript-saved-reader/SKILL.md) · Find must not take focus from an attached sheet. Otherwise typing while exporting may go to the reader.

[SVG](statecharts/flows/SavedReader.svg) · [Mermaid source](statecharts/flows/SavedReader.mmd)

TLC reached 4 states and 6 steps. The chart draws 4 states and 3 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
SavedReaderSafety, NoDeadlock

```mermaid
---
title: "Search a saved transcript"
---
stateDiagram-v2
  s0: Reading
  s1: Find dispatched
  s2: Export panel
  s3: Panel keeps focus
  [*] --> s0
  s0 --> s1: press Command F
  s0 --> s2: open a save panel
  s2 --> s3: try Find during export
```

## Select part of a recording

[media-range skill](../.cursor/skills/verify-fscript-media-range/SKILL.md) · A trailing duration must not combine with explicit bounds. Otherwise users can transcribe a different interval from the one they intended.

[SVG](statecharts/flows/MediaRange.svg) · [Mermaid source](statecharts/flows/MediaRange.mmd)

TLC reached 5 states and 7 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
MediaRangeSafety, NoDeadlock

```mermaid
---
title: "Select part of a recording"
---
stateDiagram-v2
  s0: Choose interval
  s1: Selection parsed
  s2: Conflicting fields
  s3: Interval ready
  s4: Rejected
  [*] --> s0
  s0 --> s1: enter start and end or choose a trailing duration
  s0 --> s2: enter a start and trailing duration
  s1 --> s3: resolve against known duration
  s2 --> s4: report the conflict
```

## Transcribe a file or link

[media skill](../.cursor/skills/verify-fscript-media/SKILL.md) · Cancellation must win over a late successful exit. Otherwise a cancelled job becomes an exportable completed document.

[SVG](statecharts/flows/Media.svg) · [Mermaid source](statecharts/flows/Media.mmd)

TLC reached 8 states and 11 steps. The chart draws 8 states and 7 arrows.
The chart does not draw 4 steps that stay in one chart state.

**Rules that hold**
MediaSafety, NoDeadlock

```mermaid
---
title: "Transcribe a file or link"
---
stateDiagram-v2
  s0: Media selected
  s1: Preparing
  s2: Transcribing
  s3: Preview visible
  s4: Document ready
  s5: Job failed
  s6: Cancel requested
  s7: Cancelled with text
  [*] --> s0
  s0 --> s1: choose Transcribe
  s1 --> s2: worker becomes ready
  s2 --> s3: read partial words
  s3 --> s4: receive result and successful exit
  s3 --> s5: worker exits with an error
  s3 --> s6: press Cancel
  s6 --> s7: worker exits after cancellation
```

## Detect a truncated event

[framing skill](../.cursor/skills/verify-fscript-framing/SKILL.md) · A stream cannot finish with an incomplete event. Otherwise a lost final update could look like success.

[SVG](statecharts/flows/Framing.svg) · [Mermaid source](statecharts/flows/Framing.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
FramingSafety, NoDeadlock

```mermaid
---
title: "Detect a truncated event"
---
stateDiagram-v2
  s0: Waiting
  s1: Pending bytes
  s2: Line delivered
  s3: Truncated
  s4: Clean exit
  [*] --> s0
  s0 --> s1: receive part of an event
  s1 --> s2: receive newline
  s1 --> s3: close without newline
  s2 --> s4: close the stream
```

## Keep media jobs separate

[transcript-stream skill](../.cursor/skills/verify-fscript-transcript-stream/SKILL.md) · An update from another job cannot replace this transcript. Mixing jobs can silently corrupt exported text.

[SVG](statecharts/flows/TranscriptStream.svg) · [Mermaid source](statecharts/flows/TranscriptStream.mmd)

TLC reached 5 states and 6 steps. The chart draws 5 states and 4 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
TranscriptStreamSafety, NoDeadlock

```mermaid
---
title: "Keep media jobs separate"
---
stateDiagram-v2
  s0: Waiting
  s1: Job active
  s2: Text accepted
  s3: Unexpected ID
  s4: Rejected
  [*] --> s0
  s0 --> s1: receive the first job ID
  s1 --> s2: receive matching text
  s1 --> s3: receive another job ID
  s3 --> s4: discard mismatched update
```

## Read a completed transcript for notes

[document-input skill](../.cursor/skills/verify-fscript-document-input/SKILL.md) · An update envelope cannot be used as a completed result. Otherwise partial words may be summarized as final.

[SVG](statecharts/flows/DocumentInput.svg) · [Mermaid source](statecharts/flows/DocumentInput.mmd)

TLC reached 4 states and 5 steps. The chart draws 4 states and 3 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
DocumentInputSafety, NoDeadlock

```mermaid
---
title: "Read a completed transcript for notes"
---
stateDiagram-v2
  s0: Envelope
  s1: Result extracted
  s2: Update received
  s3: Rejected
  [*] --> s0
  s0 --> s1: read a completion
  s0 --> s2: read an update with a result field
  s2 --> s3: require a completed event
```

## Create notes from a transcript

[notes skill](../.cursor/skills/verify-fscript-notes/SKILL.md) · An unsuccessful agent must not publish notes even if it wrote text. Partial output can be mistaken for a complete summary.

[SVG](statecharts/flows/Notes.svg) · [Mermaid source](statecharts/flows/Notes.mmd)

TLC reached 7 states and 10 steps. The chart draws 6 states and 7 arrows.
The chart does not draw 3 steps that stay in one chart state.

**Rules that hold**
NotesSafety, NoDeadlock

```mermaid
---
title: "Create notes from a transcript"
---
stateDiagram-v2
  s0: Transcript ready
  s1: Agent running
  s2: Agent failed
  s3: No notes
  s4: Read response
  s5: Notes saved
  [*] --> s0
  s0 --> s1: choose Create notes
  s1 --> s2: agent exits with an error
  s1 --> s3: agent times out
  s1 --> s4: agent exits successfully
  s2 --> s3: report failure
  s4 --> s3: response is blank or unreadable
  s4 --> s5: save nonempty notes
```

## Export a saved document

[export skill](../.cursor/skills/verify-fscript-export/SKILL.md) · Starting another job while the panel is open must prevent export at the final check. Overlapping jobs can overwrite workspace status.

[SVG](statecharts/flows/Export.svg) · [Mermaid source](statecharts/flows/Export.mmd)

TLC reached 9 states and 12 steps. The chart draws 8 states and 8 arrows.
The chart does not draw 4 steps that stay in one chart state.

**Rules that hold**
ExportSafety, NoDeadlock

```mermaid
---
title: "Export a saved document"
---
stateDiagram-v2
  s0: Document ready
  s1: Save panel
  s2: Checking workspace
  s3: Dismissed
  s4: Workspace occupied
  s5: Export started
  s6: Error
  s7: Saved
  [*] --> s0
  s0 --> s1: choose Export
  s1 --> s2: choose a destination
  s1 --> s3: cancel the panel
  s1 --> s4: another job starts
  s2 --> s5: workspace is idle
  s4 --> s3: confirm while busy
  s5 --> s6: write fails
  s5 --> s7: write the file
```

## Notarize a Mac archive

[packaging skill](../.cursor/skills/verify-fscript-packaging/SKILL.md) · A rejected receipt cannot authorize stapling. Otherwise packaging can continue with an unapproved build.

[SVG](statecharts/flows/Packaging.svg) · [Mermaid source](statecharts/flows/Packaging.mmd)

TLC reached 6 states and 7 steps. The chart draws 6 states and 5 arrows.
The chart does not draw 2 steps that stay in one chart state.

**Rules that hold**
PackagingSafety, NoDeadlock

```mermaid
---
title: "Notarize a Mac archive"
---
stateDiagram-v2
  s0: Submitting
  s1: Receipt received
  s2: Rejected receipt
  s3: Stapling
  s4: Stopped
  s5: Validated
  [*] --> s0
  s0 --> s1: notary accepts the build
  s0 --> s2: notary rejects the build
  s1 --> s3: attach the approval
  s2 --> s4: report rejection
  s3 --> s5: validate the ticket and assess the app
```
