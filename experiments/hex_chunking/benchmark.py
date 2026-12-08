"""Reproducible Hex chunk-boundary oracle and paired canonical-pipeline trial."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import platform
import wave

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent


def verify_upstream():
    provenance = json.loads((HERE / 'upstream.json').read_text())
    for name, expected in provenance['sha256'].items():
        actual = hashlib.sha256((HERE / 'vendor/hex' / name).read_bytes()).hexdigest()
        if actual != expected:
            raise ValueError(f'Pinned Hex source changed: {name}')
    return provenance


def build_oracle(output, *, hybrid=False):
    verify_upstream()
    environment = os.environ.copy()
    extra = []
    if hybrid:
        generated = output.parent / (output.name + '-generated')
        generated.mkdir(exist_ok=True)
        generator = generated / 'generate'
        subprocess.run(['rustc', '--edition', '2024', str(HERE / 'native/build.rs'), '-o', str(generator)], check=True)
        environment.update(OUT_DIR=str(generated.resolve()), CARGO_MANIFEST_DIR=str(HERE / 'native'))
        subprocess.run([str(generator)], env=environment, check=True, capture_output=True)
        extra = ['--cfg', 'feature="hybrid"']
    subprocess.run(['rustc', '--edition', '2024', '-O', str(HERE / 'oracle.rs'),
                    *extra, '-o', str(output)], env=environment, check=True)
    return output


def cuts(oracle, pcm, source, feed_frames=320):
    result = subprocess.run([str(oracle), str(pcm), source, str(feed_frames)],
                            capture_output=True, text=True, check=True)
    return [json.loads(line) for line in result.stdout.splitlines()]


def make_plan(oracle, directory):
    tracks = {}
    for source in ('microphone', 'system'):
        wav = directory / f'{source}.wav'
        with wave.open(str(wav)) as audio:
            if (audio.getnchannels(), audio.getsampwidth(), audio.getframerate()) != (1, 2, 16000):
                raise ValueError('Expected mono 16-kHz PCM16')
            frames = audio.getnframes()
            data = audio.readframes(frames)
        pcm = directory / f'{source}.oracle.pcm'
        pcm.write_bytes(data)
        decisions = cuts(oracle, pcm, source)
        through = 0
        for cut in decisions:
            if not (cut['core_start_frame'] == through
                    and 0 <= cut['input_start_frame'] <= through < cut['core_end_frame']
                    <= cut['available_at_frame'] <= frames):
                raise ValueError('Noncontiguous or noncausal chunk plan')
            through = cut['core_end_frame']
        dropped = frames - through
        # Hex omits a final <300-ms remainder. Preserve actual retained audio
        # in our experiment rather than silently dropping a possible short word.
        if dropped:
            decisions.append(dict(core_start_frame=through, core_end_frame=frames,
                                  input_start_frame=through, available_at_frame=frames,
                                  final_only=True))
        tracks[source] = dict(frames=frames, pcm_sha256=hashlib.sha256(data).hexdigest(),
                              oracle_unemitted_tail_frames=dropped, cuts=decisions)
    plan = dict(version=1, rate=16000, oracle=verify_upstream(), tracks=tracks)
    path = directory / 'hex-plan.json'
    path.write_text(json.dumps(plan, indent=2) + '\n')
    return path


def retained_audio_audit(directory, reference, oracle):
    sessions = list((directory / 'sessions').iterdir())
    if len(sessions) != 1:
        raise ValueError('Expected exactly one saved session')
    audit = {}
    for source in ('microphone', 'system'):
        expected = (directory / f'{source}.oracle.pcm').read_bytes()
        actual = (sessions[0] / f'{source}.pcm').read_bytes()
        if abs(len(actual) - len(expected)) > 3200:
            raise ValueError('Paced fixture tail differs by more than 100 ms')
        audit[source] = dict(reference_frames=len(expected) // 2, retained_frames=len(actual) // 2,
                             reference_pcm_sha256=hashlib.sha256(expected).hexdigest(),
                             pcm_sha256=hashlib.sha256(actual).hexdigest(),
                             capture_clock_difference_frames=(len(actual) - len(expected)) // 2)
        trace = directory / 'hex-live-cuts.jsonl'
        if trace.exists():
            observed = [json.loads(line) for line in trace.read_text().splitlines()
                        if json.loads(line)['source'] == source]
            independent = cuts(oracle, sessions[0] / f'{source}.pcm', source)
            through = independent[-1]['core_end_frame'] if independent else 0
            audit[source]['oracle_unemitted_tail_frames'] = len(actual) // 2 - through
            if through < len(actual) // 2:
                independent.append(dict(core_start_frame=through, core_end_frame=len(actual) // 2,
                                        input_start_frame=through, available_at_frame=len(actual) // 2,
                                        final_only=True))
            fields = ('core_start_frame', 'core_end_frame', 'input_start_frame', 'final_only')
            if [[cut[k] for k in fields] for cut in observed] != [[cut[k] for k in fields] for cut in independent]:
                raise ValueError(f'Live Hex cuts differ from the independent retained-PCM oracle: {source}')
            for left, right in zip(independent, observed):
                if not left['available_at_frame'] <= right['available_at_frame'] <= left['available_at_frame'] + 1600:
                    raise ValueError('Live cut decision escaped the 100-ms source delivery bound')
            audit[source]['live_cuts_match_independent_oracle'] = True
            audit[source]['live_cut_count'] = len(observed)
    return audit


def compare(runs):
    pairs = {}
    for run in runs:
        pairs.setdefault((run['case'], run['repetition']), {})[run['arm']] = run
    checks = []
    for (case, repetition), pair in pairs.items():
        if len(pair) != 2:
            continue
        control, candidate = pair['control'], pair['hex']
        for key in ('reference_sha256', 'plan_sha256', 'model'):
            if control[key] != candidate[key]:
                raise ValueError(f'Paired run changed {key}')
        def check(name, accepted, **details):
            checks.append(dict(case=case, repetition=repetition, check=name,
                               passed=bool(accepted), **details))
        for key in ('word_errors', 'speaker_word_errors'):
            if control[key] is not None:
                check(key, candidate[key] <= control[key] + (1 if case != 'long' else 0),
                      control=control[key], candidate=candidate[key])
        check('labeled_coverage', candidate['labeled_word_fraction'] >= control['labeled_word_fraction'] - .01)
        check('speaker_count', candidate['hypothesis_speakers'] == control['hypothesis_speakers'])
        for key in ('cold_process_to_first_text_s', 'first_two_speakers_s',
                    'warm_latest_text_age_p95_s', 'stop_to_completed_s'):
            left, right = control[key], candidate[key]
            check(key, left is not None and right is not None and right <= left + .5,
                  control=left, candidate=right)
        for key in ('asr_calls', 'asr_input_seconds'):
            ratio = candidate[key] / control[key]
            check(key, ratio <= (.7 if case in ('alternating', 'long') else 1.), ratio=ratio)
    for key in ('word_errors', 'speaker_word_errors'):
        comparable = [p for p in pairs.values() if len(p) == 2 and p['control'][key] is not None]
        left = sum(p['control'][key] for p in comparable)
        right = sum(p['hex'][key] for p in comparable)
        checks.append(dict(check='aggregate_' + key, control=left, candidate=right, passed=right <= left))
    return dict(checks=checks, passed=sum(c['passed'] for c in checks),
                failed=sum(not c['passed'] for c in checks))


def main():
    if str(ROOT) not in sys.path:
        sys.path.insert(0, str(ROOT))
    from scripts import benchmark_meeting_pipeline as shared
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--control', type=Path, required=True)
    parser.add_argument('--candidate', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--speaker-model-dir', type=Path, required=True)
    parser.add_argument('--model', default='parakeet-ultra')
    parser.add_argument('--case', action='append', choices=(*shared.CASES, *shared.EXTRA_CASES))
    parser.add_argument('--resume', action='store_true')
    args = parser.parse_args()
    output = args.output_dir.resolve()
    cases = args.case or [*shared.CASES, 'three-voices']
    # Failed preflight must not leave a directory that looks like a trial.
    verify_upstream()
    shared.require_speaker_cache(args.speaker_model_dir)
    voices = shared.sources(third_voice='three-voices' in cases)
    output.mkdir(parents=True, exist_ok=args.resume)
    oracle = build_oracle(output / 'hex-oracle')
    binaries = dict(control=args.control.resolve(), hex=args.candidate.resolve())
    configuration = dict(model=args.model, cases=cases,
                         binary_sha256={k: shared.digest(v) for k, v in binaries.items()},
                         speaker_sha256={k: shared.digest(v.parent / 'FastTranscriptSpeakers') for k, v in binaries.items()},
                         oracle=verify_upstream(), patch_sha256=shared.digest(HERE / 'candidate.patch'))
    from experiments.hex_chunking.build_candidate import provenance
    candidate_source = json.loads((binaries['hex'].parent / 'provenance.json').read_text())
    current_source = provenance(binaries['hex'], binaries['hex'].parent / 'FastTranscriptSpeakers')
    for key in ('source_base_commit', 'patch_sha256', 'binary_sha256', 'speaker_binary_sha256', 'adapter_sha256'):
        if candidate_source[key] != current_source[key]:
            raise ValueError(f'Candidate source fingerprint changed: {key}')
    configuration['candidate_source'] = candidate_source
    configuration['measurement_driver_sha256'] = shared.digest(ROOT / 'scripts/benchmark_meeting_pipeline.py')
    if len(set(configuration['speaker_sha256'].values())) != 1:
        raise ValueError('Both arms must use the identical private speaker worker')
    path = output / 'report.json'
    if args.resume:
        report = json.loads(path.read_text())
        if report['configuration'] != configuration:
            raise ValueError('Resume would mix different sources, binaries, models or cases')
    else:
        report = dict(protocol='hex-boundary-policy-v1', configuration=configuration,
                      machine=subprocess.check_output(['sysctl', '-n', 'machdep.cpu.brand_string'], text=True).strip(),
                      architecture=platform.machine(), macos=platform.mac_ver()[0],
                      scope='Same Fast Transcript pipeline/model/speakers; isolated causal Hex boundary policy; no devices',
                      timing_scope='Fresh process per arm/case, cached downloads, uncontrolled OS filesystem cache; warm calls retain engine; compilation and preparation excluded',
                      work_scope='Every ASR request including overlaps; adapter IPC included; speaker work measured separately after ASR',
                      normalization_scope='Identical source WAVs through unchanged capture normalization; each run aligns/resamples against its own capture clock, so retained PCM hashes may differ. Candidate cut traces are checked against an independent oracle on actual retained PCM.',
                      sampling_scope='One observation per arm/case; alternating paired order; not a statistical speedup claim',
                      complete=False, runs=[])
        path.write_text(json.dumps(report, indent=2) + '\n')
    for index, case in enumerate(cases):
        order = ('control', 'hex') if index % 2 == 0 else ('hex', 'control')
        for arm in order:
            if any(r['case'] == case and r['arm'] == arm for r in report['runs']):
                continue
            directory = output / arm / f'{case}-1'
            reference = shared.prepare_case(directory, case, voices)
            plan = make_plan(oracle, directory)
            print(f'Running {arm}/{case}: {reference["frames"] / 16000:.1f}s', flush=True)
            extra = {'FSCRIPT_MEETING_HEX_CHUNKS': '1',
                     'FSCRIPT_MEETING_HEX_CUT_TRACE': str(directory / 'hex-live-cuts.jsonl')} if arm == 'hex' else {}
            metrics = shared.run_case(binaries[arm], directory, reference, args.model,
                                      args.speaker_model_dir.resolve(), extra_environment=extra)
            metrics.update(arm=arm, repetition=1, run_directory=str(directory),
                           source_audio=retained_audio_audit(directory, reference, oracle),
                           oracle_unemitted_tail_frames={k: t['oracle_unemitted_tail_frames'] for k, t in json.loads(plan.read_text())['tracks'].items()},
                           plan_sha256=shared.digest(plan), reference_sha256=shared.digest(directory / 'reference.json'))
            report['runs'].append(metrics)
            report['acceptance'] = compare(report['runs'])
            path.write_text(json.dumps(report, indent=2) + '\n')
            print(json.dumps({k: metrics[k] for k in ('arm', 'case', 'word_errors', 'speaker_word_errors', 'cold_process_to_first_text_s', 'asr_calls', 'asr_input_seconds')}), flush=True)
    for metrics in report['runs']:
        if 'isolated_speaker_work' not in metrics:
            arm = metrics['arm']
            metrics['isolated_speaker_work'] = shared.measure_speaker_work(
                binaries[arm].parent / 'FastTranscriptSpeakers', args.speaker_model_dir.resolve(),
                Path(metrics['run_directory']))
            path.write_text(json.dumps(report, indent=2) + '\n')
    report['complete'] = True
    path.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report['acceptance']), flush=True)


if __name__ == '__main__':
    main()
