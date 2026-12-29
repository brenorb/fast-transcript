# Three reproduced verification findings

[Source map](state-machines.md) · [User flows](user-flows.md)

These existing failures were reproduced against product revision `6909826`.
The speaker timestamp and empty-suite failures have since been fixed. The wheel naming issue remains open. Default configurations expose the first two. The third
requires the alternate wheel name configuration. For each diagram the numbered
path is pstack's shortest counterexample. The charts omit same-label steps.

| Rule | Harm | Real replay |
|---|---|---|
| [TimestampFromFirstSegment](#turns) | A merged turn should start at the first segment's timestamp. | A single unnamed segment from 5 to 6 seconds prints at 0 seconds. |
| [ValidationHasCases](#validationcoverage) | A validation report should require at least one case. | The expected protocol and an empty manifest list produce a report with zero checked repetitions. |
| [BuiltWheelHasLauncher](#wheel) | A built wheel should contain the binary under the launcher's expected name. | A version-matching renamed file passes staging. The staged Python entry point exits 1. |

## Reproduce

Run these from the repo root. The Rust test is expected to fail. It only edits a
fresh scratch checkout. On the current checkout the Rust regression is built in and should pass. The validator fixture now requires rejection. The wheel fixture still demonstrates the historical failure.

```sh
skills=.cursor/skills
tmp=$(mktemp -d)
git archive 6909826 | tar -x -C "$tmp"
python3 "$skills/verify-fscript-rendering/references/extend-render-tests.py" "$tmp/src/output.rs"
(cd "$tmp" && cargo test --locked --lib first_unlabeled_turn_keeps_its_start_time)
uv run --no-project --with jiwer==4.0.0 python "$skills/verify-fscript-benchmark-reporting/references/check-validation-gate.py"
python3 "$skills/verify-fscript-python-package/references/check-wheel-name.py"
```

The wheel fixture selects the Linux branch to isolate file naming from the
macOS speaker helper. It intercepts the build subprocess and invokes the real
launcher from the staged package. It does not upload or install a wheel.
The benchmark check exercises the protocol gate with an incorrect protocol
before retrying with the expected one. It does not measure an ASR engine.

## How the checks were challenged

The 45 new checks reached 295 states summed across independent models.
Each declared guard edit was applied in a disposable source copy, checked
through its explicit model mapping, then checked again on the original.
These are model mutation checks. The SHA-256 gate flags unrelated edits
for human review. It does not prove equivalence between source and model.

Two additional edits were compiled in a disposable Swift package. Replacing
the clipboard comparison with `true` broke
`testDeliveryRequiresUnchangedClipboardFocusAndGrantAfterRelease`. Accepting
empty speech broke `testLastMeetingUsesRecordingDateAndOnlyCompletedSpeech`.
Together the two tests had four failed assertions. Both passed after restoring
the files. No other new scratch variants were compiled.

## Rebuild the failure diagrams

Set up Java and TLC as in the [source map](state-machines.md#run-locally).
Set `PSTACK_STATECHART` to the executable from the pstack skill.

```sh
tmp=$(mktemp -d)
skills=.cursor/skills
cp "$skills/verify-fscript-rendering/Turns.tla" "$skills/verify-fscript-rendering/Turns.cfg" docs/statecharts/speaker-timestamps.view.mjs "$tmp/"
cp "$skills/verify-fscript-benchmark-reporting"/ValidationCoverage.* "$skills/verify-fscript-benchmark-reporting/validation.mjs" "$tmp/"
cp "$skills/verify-fscript-python-package/Wheel.tla" "$skills/verify-fscript-python-package/Wheel-name.cfg" "$skills/verify-fscript-python-package/wheel-name.mjs" "$tmp/"
cd "$tmp"
"$PSTACK_STATECHART" Turns.tla --config Turns.cfg --view speaker-timestamps.view.mjs --out turns
"$PSTACK_STATECHART" ValidationCoverage.tla --config ValidationCoverage.cfg --view validation.mjs --out empty-suite
"$PSTACK_STATECHART" Wheel.tla --config Wheel-name.cfg --view wheel-name.mjs --out launcher
```

## Turns

TLC reached 22 states and 38 steps. The chart draws 6 states and 5 arrows.
The chart does not draw 27 steps that stay in one chart state.

### TimestampFromFirstSegment breaks
The shortest path has 2 steps:
0. Transcript ready
1. First segment has no speaker label: Unlabeled turn buffered without start time
2. Render the final turn: First turn printed at zero

### Rules that hold
NoDeadlock

[SVG](statecharts/flows/Turns.svg) · [Mermaid](statecharts/flows/Turns.mmd)

```mermaid
---
title: "Timestamp the first speaker turn"
---
stateDiagram-v2
  state "Legend" as legend {
    lg0: Breaks TimestampFromFirstSegment
    lg1: Path to the TimestampFromFirstSegment bug
  }
  class lg0 breaks
  class lg1 bugPath
  s0: Transcript ready
  s1: Turn buffered with its start time
  s2: Unlabeled turn buffered without start time
  s3: Empty transcript
  s4: Turns printed with their start times
  s5: First turn printed at zero
  [*] --> s0
  s0 --> s1: First labeled segment supplies its start time
  s0 --> s2: First segment has no speaker label
  s0 --> s3: Render the final turn
  s1 --> s4: Render the final turn
  s2 --> s5: Render the final turn or Speaker changes and flushes the opening turn
  classDef breaks fill:#ffecee,stroke:#e72e3b,stroke-width:2.5px,color:#cd2834
  class s0 bugPath
  class s2 bugPath
  class s5 breaks
  class s5 bugPath
```

## ValidationCoverage

TLC reached 10 states and 10 steps. The chart draws 7 states and 6 arrows.
The chart does not draw 4 steps that stay in one chart state.

### ValidationHasCases breaks
The shortest path has 2 steps:
0. Empty suite submitted
1. protocol matches: Empty suite accepted
2. write validation report: Empty suite reported

### Rules that hold
NoDeadlock

[SVG](statecharts/flows/ValidationCoverage.svg) · [Mermaid](statecharts/flows/ValidationCoverage.mmd)

```mermaid
---
title: "Can a benchmark pass without running a case?"
---
stateDiagram-v2
  state "Legend" as legend {
    lg0: Breaks ValidationHasCases
    lg1: Path to the ValidationHasCases bug
  }
  class lg0 breaks
  class lg1 bugPath
  s0: Empty suite submitted
  s1: One case submitted
  s2: Rejected
  s3: Empty suite accepted
  s4: One case accepted
  s5: Empty suite reported
  s6: One case reported
  [*] --> s0
  [*] --> s1
  s0 --> s2: protocol mismatch
  s1 --> s2: protocol mismatch
  s0 --> s3: protocol matches
  s1 --> s4: protocol matches
  s3 --> s5: write validation report
  s4 --> s6: write validation report
  classDef breaks fill:#ffecee,stroke:#e72e3b,stroke-width:2.5px,color:#cd2834
  class s0 bugPath
  class s3 bugPath
  class s5 breaks
  class s5 bugPath
```

## Wheel

TLC reached 24 states and 28 steps. The chart draws 6 states and 7 arrows.
The chart does not draw 12 steps that stay in one chart state.

### BuiltWheelHasLauncher breaks
The shortest path has 3 steps:
0. Check version
1. version matches: Version accepted
2. copy the supplied filename: Files staged
3. use renamed binary: Launcher missing

### Rules that hold
NoDeadlock

[SVG](statecharts/flows/Wheel.svg) · [Mermaid](statecharts/flows/Wheel.mmd)

```mermaid
---
title: "Can the installed command find its binary?"
---
stateDiagram-v2
  state "Legend" as legend {
    lg0: Breaks BuiltWheelHasLauncher
    lg1: Path to the BuiltWheelHasLauncher bug
  }
  class lg0 breaks
  class lg1 bugPath
  s0: Check version
  s1: Build stopped
  s2: Version accepted
  s3: Files staged
  s4: Launcher missing
  s5: Launcher present
  [*] --> s0
  s0 --> s1: binary missing or invalid
  s0 --> s2: version matches
  s2 --> s3: copy the supplied filename
  s2 --> s1: build fails
  s3 --> s1: build fails
  s3 --> s4: use renamed binary
  s3 --> s5: use expected name
  classDef breaks fill:#ffecee,stroke:#e72e3b,stroke-width:2.5px,color:#cd2834
  class s0 bugPath
  class s2 bugPath
  class s3 bugPath
  class s4 breaks
  class s4 bugPath
```
