"""Render the complete three-way study and its separate startup cross-check."""
import argparse
import copy
import json
from pathlib import Path

ARMS = ('control', 'hex', 'hybrid')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    parser.add_argument('--startup-repeat', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    r = json.loads(args.report.read_text())
    repeat = json.loads(args.startup_repeat.read_text())
    for report in (r, repeat):
        if not report['complete'] or len(report['runs']) != 3 * len(report['configuration']['cases']):
            raise ValueError('The primary study and startup cross-check must be complete')
        for run in report['runs']:
            if run['arm'] == 'hex':
                assert all(x['live_cuts_match_independent_oracle'] for x in run['source_audio'].values())
            if run['arm'] == 'hybrid':
                assert all(x['live_hints_match_independent_oracle'] for x in run['hint_audit'].values())
    for key in ('model', 'sources', 'speaker_sha256', 'upstream', 'measurement_driver_sha256', 'hybrid_driver_sha256'):
        if r['configuration'][key] != repeat['configuration'][key]:
            raise ValueError('Startup cross-check changed ' + key)
    pairs = {}
    for run in r['runs']:
        pairs.setdefault(run['case'], {})[run['arm']] = run
    def value(x, percent=False):
        if x is None: return 'n/a'
        if percent: return f'{100*x:.2f}%'
        if isinstance(x, int): return str(x)
        return f'{x:.3f}'
    def table(columns):
        text = ['| Case | ' + ' | '.join(c[0] for c in columns) + ' |',
                '| --- | ' + ' | '.join('---:' for _ in columns) + ' |']
        for case in r['configuration']['cases']:
            cells = [' / '.join(value(pairs[case][a][key], pct) for a in ARMS) for _,key,pct in columns]
            text.append('| ' + case + ' | ' + ' | '.join(cells) + ' |')
        return '\n'.join(text)
    quality = table([('Word errors','word_errors',False),('Speaker-word errors','speaker_word_errors',False),
                     ('WER','wer',True),('cpWER','cpwer',True),('Labeled coverage','labeled_word_fraction',True)])
    latency = table([('Cold first text (s)','cold_process_to_first_text_s',False),
                     ('First two people (s)','first_two_speakers_s',False),
                     ('Latest-cue age p95 (s)','warm_latest_text_age_p95_s',False),
                     ('Changed-text gap p95 (s)','visible_update_gap_p95_s',False),
                     ('Stop → complete (s)','stop_to_completed_s',False)])
    work = table([('ASR calls','asr_calls',False),('ASR input (s)','asr_input_seconds',False),
                  ('ASR request time (s)','asr_wall_s',False),('Live events','update_events',False),('Live bytes','update_bytes',False)])
    setup = table([('Readiness observed (s)','model_ready_observed_s',False),('Reported ASR load (s)','reported_asr_load_s',False),
                   ('Warm ASR p50 (s)','warm_asr_call_p50_s',False),('Warm ASR p95 (s)','warm_asr_call_p95_s',False)])
    totals = {a:{k:sum(x[k] for x in r['runs'] if x['arm']==a and x[k] is not None)
                 for k in ('word_errors','speaker_word_errors','asr_calls','asr_input_seconds','asr_wall_s')} for a in ARMS}
    aggregate = ['| Metric | Canonical | Hex-style | Hybrid |','| --- | ---: | ---: | ---: |']
    labels = {'word_errors': 'Word errors (non-overlap)', 'speaker_word_errors': 'Speaker-word errors (all cases)',
              'asr_calls': 'ASR calls', 'asr_input_seconds': 'Processed ASR audio (s)',
              'asr_wall_s': 'ASR request time (s)'}
    for key in totals['control']:
        aggregate.append('| ' + labels[key] + ' | ' + ' | '.join(value(totals[a][key]) for a in ARMS) + ' |')
    counts = r['acceptance']
    summary = '; '.join(f"{a}: {counts[a]['passed']} passed, {counts[a]['failed']} failed" for a in ('hex','hybrid'))
    failures = '\n'.join(f"- {a} / {c.get('case','aggregate')}: `{c['check']}`"
                         for a in ('hex','hybrid') for c in counts[a]['checks'] if not c['passed'])
    cross = ['| Arm | Cold first text (s) | Readiness (s) | Warm request p95 (s) | Word errors |',
             '| --- | ---: | ---: | ---: | ---: |']
    for a in ARMS:
        x=next(x for x in repeat['runs'] if x['arm']==a)
        cross.append('| ' + a + ' | ' + ' | '.join(value(x[k]) for k in ('cold_process_to_first_text_s','model_ready_observed_s','warm_asr_call_p95_s','word_errors')) + ' |')
    cross_work = ['| Arm | ASR calls | Input (s) | Request time (s) | Cue age p95 (s) | Stop (s) |',
                  '| --- | ---: | ---: | ---: | ---: | ---: |']
    for a in ARMS:
        x=next(x for x in repeat['runs'] if x['arm']==a)
        cross_work.append('| ' + a + ' | ' + ' | '.join(value(x[k]) for k in
            ('asr_calls','asr_input_seconds','asr_wall_s','warm_latest_text_age_p95_s','stop_to_completed_s')) + ' |')
    model = r['runs'][0]['model']
    decision = ('The hybrid passes all unchanged adoption checks in the primary study.' if counts['hybrid']['failed']==0
                else 'The hybrid does not pass all unchanged adoption checks; keep the current real-time default.')
    text=f'''# Bounded pause hints: three-way comparison

Each cell is **canonical / Hex-style / hybrid**, in that order. This compares
three scheduling policies inside Fast Transcript, using fresh observations for
all three. It is not a complete-app or model comparison. Production is unchanged.

## Decision and totals

{decision}

Original acceptance checks: **{summary}**. Startup cross-checks below are separate;
they do not replace the first observation or silently change the primary gates.

{chr(10).join(aggregate)}

Non-overlap word totals exclude the undefined global ordering during overlap.
Speaker-word totals include all cases. The repeated long fixture has more weight
in totals; use per-case tables too. Request-time observations are not statistical
speedup claims.

## Quality

{quality}

cpWER scores words per voice after optimal label permutation. The third-voice
case has two different people sharing system audio. References are complete
Portuguese/JFK utterances plus held-out LibriSpeech utterances, not clips selected
around candidate boundaries. All source/model hashes are checked across arms.

## End-to-end latency

{latency}

Latest-cue age is a coarse timestamp freshness proxy, not word-emission latency.
Changed-text gaps are separate. Cold first text includes process/model startup;
Stop freezes capture and drains that policy's existing schedule.

## Actual recognition work

{work}

Every ASR request counts, including drafts, speaker partitions and context.
Timers include adapter IPC and backend synchronization. Separate speaker-model
work is in the JSON; isolated CPU and ASR timers must not be summed into live
elapsed time because production can overlap them.

## Cold setup and retained-engine warm calls

{setup}

The first canonical alternating observation had unusually slow cold startup
(model readiness about 5.2 s; first text about 12.9 s). No competing inference or
build process was found in the process check. The original data is retained.
After the primary suite, the same alternating scenario was repeated for all three
arms to cross-check startup conditions. This repeat is not pooled into totals or
used to replace the original observation:

{chr(10).join(cross)}

Startup/backlog conditions can also change draft request counts. Keep the
cross-check's complete work/latency observations separate too:

{chr(10).join(cross_work)}

## Exact hybrid and causality

The hybrid retains canonical's early drafts, two-second cadence (one-second
empty retry), eight-second maximum revisable window and half-second context.
Hex's original pause/valley math supplies causal soft-boundary hints, with its
detector ceiling mechanically reduced from fourteen to eight seconds. Generated
source changes only that constant; inner doc comments are made include-compatible.
Hard-cut endpoints and Stop tails supply no hints. Hints must be at least three
seconds beyond the current core start and inside its existing eight-second bound.

An unconfirmed hint splits the draft while recognition continues over the
remaining available tail. It cannot freeze text at the hinted endpoint. Existing
speaker confirmation, exact-silence proof, stable IDs/revisions, immutable
committed words, shared projection, incremental edits and durable PCM remain.
No second recognizer, VAD change, gain change or call-app UI hint is introduced.

Both detectors receive actual normalized PCM. Independent retained-PCM replay
checks all live hint/cut positions and availability within the 100 ms input-batch
width. Capture clock alignment is unchanged and can resample/shift each run's PCM;
input WAVs match exactly. Tests compare the hybrid without hints to the exact
baseline implementation from its archived commit, rather than another wrapper
around the hybrid. The frozen Hex binary/source is verified against `7add54d`.

## Observed echo interaction

The hybrid's echo reading repeats `what your country can do for you` across
the two remote turns. Its raw microphone/system cue boundaries differ: one
microphone interval starts at about 20.5 s while the system's longer cue still
contains that phrase. The shared reading cleanup is held fixed in all arms.
This is an observed final-reading regression consistent with sensitivity to
independent per-track boundaries; it does not isolate a fault in the acoustic
pause detector. Live detector replay still matches the original boundary math.
No cleanup rule or threshold was changed to improve this candidate's score.

## Scope

Host: **{r['machine']}**, {r['architecture']}, macOS {r['macos']}. ASR:
**{model['name']}**, local **{model['device']}**, runtime {model['runtime']},
revision `{model['revision']}`. All arms use the identical adjacent FluidAudio
LS-EEND DIHARD III 500 ms worker on local CoreML CPU.

One fresh process per arm/case; downloads cached, OS filesystem cache uncontrolled,
and warm requests retain their loaded engine. Order rotates by case, giving each
arm each position twice. Fixtures/oracles/builds are prepared outside pacing;
runtime initialization/first-call backend work stay in cold observations. The
harness launches no competing model or build during pacing. No capture devices
open. These are fixture-specific controlled observations, not general meeting
accuracy estimates. Opening utterances are shared across startup cases. No memory
requirement is inferred from process state.

## Recommendation scope

Keep the current canonical live default. The measured hybrid retains early
draft requests on growing prefixes; a later acoustic boundary cannot refund
that work. Unlike Hex-style completed chunks, a hint can also create another
tail to recognize. The request accounting above includes both effects; this
candidate does not inherit completed-chunk savings simply by borrowing its
boundary detector.

A detector hint is not automatically a good independent cut on every
echo-correlated source. Coordinating hints across related tracks or obtaining
more reliable word-level overlap evidence would be separate, unmeasured changes;
these results do not establish that either fixes the regression. Keep the same
canonical ownership, early-draft and committed-prefix protections for any follow-up.

## Validation

All 18 primary live trials and three separate startup trials completed, followed
by their isolated speaker-work measurements. Every candidate live cut/hint audit
matched independent retained-PCM replay. After all timed inference finished,
23 benchmark checks passed, including the nine upstream pause tests. The clean
hybrid source passed 271 Rust unit tests, 17 command contracts and nine CLI I/O
checks; one manual microphone test remains ignored. Differential checks compare
the no-hint path to the exact archived canonical implementation. Properties cover
immutable commits, bounded tails/cache, causal hints, repeated polling and
continued draft-tail coverage while confirmation is pending. No GUI code changed.

## Failed primary checks

{failures or 'None.'}

[Protocol, implementation and reproduction](../../experiments/hex_chunking/HYBRID.md).
[Machine-readable report](hex-hybrid-comparison-v1.json).
'''
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.with_suffix('.md').write_text(text)
    portable=copy.deepcopy(r)
    portable['totals']=totals
    portable['startup_crosscheck']=repeat
    for report,base in [(portable,'three-way-v1'),(portable['startup_crosscheck'],'hybrid-startup-repeat-v1')]:
        for x in report['runs']:
            x['run_directory']='target/hex-chunking/'+base+'/'+x['arm']+'/'+Path(x['run_directory']).name
    args.output.with_suffix('.json').write_text(json.dumps(portable,indent=2)+'\n')
    print(summary)


if __name__=='__main__':
    main()
