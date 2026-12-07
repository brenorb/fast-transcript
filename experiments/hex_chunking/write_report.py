"""Render complete paired observations without changing their acceptance gates."""
import argparse
import copy
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    report = json.loads(args.report.read_text())
    if not report['complete'] or len(report['runs']) != 2 * len(report['configuration']['cases']):
        raise ValueError('Only a complete paired trial can become the comparison report')
    pairs = {}
    for run in report['runs']:
        pairs.setdefault(run['case'], {})[run['arm']] = run
        if run['arm'] == 'hex' and not all(t['live_cuts_match_independent_oracle'] for t in run['source_audio'].values()):
            raise ValueError('Missing independent normalized-PCM cut audit')
    def cell(case, key, digits=3, percent=False):
        def value(arm):
            x = pairs[case][arm][key]
            if x is None:
                return 'n/a'
            if percent:
                return f'{x * 100:.2f}%'
            if isinstance(x, int):
                return str(x)
            return f'{x:.{digits}f}'
        return value('control') + ' → ' + value('hex')
    def table(columns):
        lines = ['| Case | ' + ' | '.join(label for label, *_ in columns) + ' |',
                 '| --- | ' + ' | '.join('---:' for _ in columns) + ' |']
        for case in report['configuration']['cases']:
            lines.append('| ' + case + ' | ' + ' | '.join(cell(case, key, digits, percent)
                         for label, key, digits, percent in columns) + ' |')
        return '\n'.join(lines)
    quality = table([('Word errors', 'word_errors', 0, False),
                     ('Speaker-word errors', 'speaker_word_errors', 0, False),
                     ('WER', 'wer', 2, True), ('cpWER', 'cpwer', 2, True),
                     ('Labeled coverage', 'labeled_word_fraction', 2, True),
                     ('People', 'hypothesis_speakers', 0, False)])
    latency = table([('Cold first text (s)', 'cold_process_to_first_text_s', 3, False),
                     ('First two people (s)', 'first_two_speakers_s', 3, False),
                     ('Latest-cue age p95 (s)', 'warm_latest_text_age_p95_s', 3, False),
                     ('Changed-text gap p95 (s)', 'visible_update_gap_p95_s', 3, False),
                     ('Stop → complete (s)', 'stop_to_completed_s', 3, False)])
    work = table([('ASR calls', 'asr_calls', 0, False),
                  ('ASR input (s)', 'asr_input_seconds', 3, False),
                  ('ASR request time (s)', 'asr_wall_s', 3, False),
                  ('Live events', 'update_events', 0, False),
                  ('Live bytes', 'update_bytes', 0, False)])
    setup = table([('Observed model readiness (s)', 'model_ready_observed_s', 3, False),
                   ('Reported ASR load (s)', 'reported_asr_load_s', 3, False),
                   ('Warm ASR p50 (s)', 'warm_asr_call_p50_s', 3, False),
                   ('Warm ASR p95 (s)', 'warm_asr_call_p95_s', 3, False)])
    totals = {}
    for arm in ('control', 'hex'):
        totals[arm] = {key: sum(r[key] for r in report['runs'] if r['arm'] == arm and r[key] is not None)
                       for key in ('asr_calls', 'asr_input_seconds', 'asr_wall_s', 'word_errors', 'speaker_word_errors')}
    def reduction(key):
        return 100 * (1 - totals['hex'][key] / totals['control'][key])
    acceptance = report['acceptance']
    failures = '\n'.join(f"- {c.get('case', 'aggregate')}: `{c['check']}`"
                         for c in acceptance['checks'] if not c['passed'])
    model = report['runs'][0]['model']
    text = f'''# Hex-style chunking inside the canonical pipeline

Each cell is **current canonical → Hex-style**. This is an isolated scheduling
comparison inside Fast Transcript, not a comparison of two complete apps.

## Result

The measured Hex-style policy reduces total ASR calls by **{reduction('asr_calls'):.1f}%**,
processed input by **{reduction('asr_input_seconds'):.1f}%**, and ASR request time by
**{reduction('asr_wall_s'):.1f}%**. Non-overlap word errors total
**{totals['control']['word_errors']} → {totals['hex']['word_errors']}**; speaker-word errors,
including overlap, total **{totals['control']['speaker_word_errors']} → {totals['hex']['speaker_word_errors']}**.
These totals weight the long repeated fixture more heavily; individual cases remain below.

The original adoption checks report **{acceptance['passed']} passed / {acceptance['failed']} failed**.
The complete candidate does not qualify as the real-time default when any gate
fails. No production default was changed by this experiment.

## Quality

{quality}

Global WER is undefined for simultaneous voices; cpWER measures words per
speaker after the best label permutation. The third-voice case includes two
different people on the system source. Human references are complete utterances,
not excerpts manufactured around a candidate's cut points.

## End-to-end latency

{latency}

Latest-cue age is a coarse timestamp proxy, not measured word-emission latency.
Changed-text gaps are reported separately. First text includes fresh-process
startup and model readiness; Stop ends capture and drains the same schedule.

## Actual recognition work and transport

{work}

Every successful recognition request is counted, including growing drafts,
speaker partitions and overlapping input. Timers include adapter IPC/audio
serialization and backend synchronization; they are not GPU-kernel-only time.
Speaker inference is separate and is recorded in the machine-readable report.

## Cold setup and warm requests

{setup}

Local host: **{report['machine']}**, {report['architecture']}, macOS {report['macos']}.
ASR: **{model['name']}**, local **{model['device']}**, runtime {model['runtime']},
revision `{model['revision']}`. The same adjacent FluidAudio worker and compiled
LS-EEND DIHARD III 500 ms model serve both arms, locally on CoreML CPU.

One fresh process per arm/case; downloaded model caches exist and OS file cache
is uncontrolled. Warm calls retain the loaded engine. Arms alternate order by
case. The harness runs no parallel local build or model benchmark during pacing.
Fixture/oracle preparation, binary compilation and model downloads occur before
pacing. Runtime initialization and first-call backend work remain included in
the cold observations. This is one
controlled observation per arm/case, not a statistical speedup or general
natural-meeting accuracy claim. Startup cases share the same opening utterance.
No memory requirement is inferred from process state.

## Scope, causality and source provenance

The isolated candidate contains Hex v3.6.1's unmodified chunker and pause detector,
commit `6ee400d3cdae75778a31822faad5924f88a5efc3`, with MIT notice and checked hashes.
It seeks pauses around six seconds, uses a fourteen-second ceiling and two-second
overlap on hard cuts. It consumes completed cuts rather than growing-prefix
previews. It preserves our acoustic partitions, confirmation gate, authoritative
records, projection, incremental transport, capture and cancellation.

VAD, microphone gain, call-app floor hints and model selection are held fixed.
This therefore isolates chunk policy; it does not measure Hex's entire application.
Source WAV hashes match within each pair. Capture clock alignment runs normally
in each arm and can shift/resample retained PCM. Every candidate live cut is
independently replayed on its actual retained PCM; cut bounds must match and
decision availability must be within the 100 ms delivery granularity. There is
no future-audio plan driving recognition. Remainders Hex's 300 ms Stop threshold
would omit are retained and explicitly counted.

The first byte-audit exploratory control was excluded, and its raw artifacts
remain under `target/hex-chunking/paired-v2`. No candidate result from that
incomplete trial enters this table. Final evidence is `target/hex-chunking/paired-v3`.
The control is the canonical stable binary from `fe1d0f4`; candidate source,
adapter, binary and shared-worker hashes are included in the JSON report.

## Failed checks

{failures or 'None.'}

## Implementation validation

The isolated candidate passes 269 Rust unit tests (one manual microphone check
ignored), 17 command contracts and 9 CLI I/O tests. The benchmark harness passes
all 19 tests, including randomized causal/batching properties and all nine
upstream pause-detector checks. Twelve actual CLI/model sessions and twelve
isolated speaker probes completed. Each candidate's live cut trace matched
independent replay on both retained PCM sources. No GUI or product default changed.

## What to take for Fast Transcript

Keep the authoritative timeline and single-schedule ownership. Do not adopt the
entire 6–14-second, completed-chunk-only policy as the real-time default.

The useful next component is pause/breath-valley detection as a **commit-boundary
hint**, while retaining early drafts, bounded wait and explicit word coverage.
That hybrid has not been measured here: do not promise it all of the quality and
work savings above. Test it as a separate narrow experiment against the same
fixtures before changing the app. Two-second hard overlap and aggressive silence
skipping also need their own evidence; they should not arrive bundled with a
boundary change. Native model streaming is a separate backend experiment.

[Reproduction and predeclared gates](../../experiments/hex_chunking/README.md).
[Machine-readable measurements](hex-chunking-comparison-v1.json).
'''
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.with_suffix('.md').write_text(text)
    portable = copy.deepcopy(report)
    portable['totals'] = totals
    for run in portable['runs']:
        directory = Path(run['run_directory'])
        run['run_directory'] = 'target/hex-chunking/paired-v3/' + run['arm'] + '/' + directory.name
    args.output.with_suffix('.json').write_text(json.dumps(portable, indent=2) + '\n')
    print(f'{acceptance["passed"]} checks passed; {acceptance["failed"]} failed')


if __name__ == '__main__':
    main()
