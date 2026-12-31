"""Fresh three-way comparison: canonical, completed Hex chunks, bounded hints."""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import platform
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from experiments.hex_chunking import benchmark as original
from experiments.hex_chunking.build_candidate import provenance
from scripts import benchmark_meeting_pipeline as shared

FROZEN = '7add54d3d9a1e1549cef21dd20ece533c8e21c02'
ARMS = ('control', 'hex', 'hybrid')


def blob(path):
    return subprocess.check_output(['git', 'show', f'{FROZEN}:{path}'], cwd=ROOT)


def frozen_payload(binary, arm):
    historical = json.loads(blob('docs/benchmarks/hex-chunking-comparison-v1.json'))['configuration']
    if shared.digest(binary) != historical['binary_sha256'][arm]:
        raise ValueError(f'Frozen {arm} binary changed')
    if shared.digest(binary.parent / 'FastTranscriptSpeakers') != historical['speaker_sha256'][arm]:
        raise ValueError(f'Frozen {arm} speaker worker changed')
    if arm == 'hex':
        expected = historical['candidate_source']
        if json.loads((binary.parent / 'provenance.json').read_text()) != expected:
            raise ValueError('Frozen Hex provenance changed')
        for path, digest in expected['adapter_sha256'].items():
            if hashlib.sha256(blob('experiments/hex_chunking/' + path)).hexdigest() != digest:
                raise ValueError('Historical Hex adapter source changed')
        if hashlib.sha256(blob('experiments/hex_chunking/candidate.patch')).hexdigest() != expected['patch_sha256']:
            raise ValueError('Historical Hex patch changed')
        return dict(source_commit=FROZEN, **expected)
    return dict(source_base_commit='fe1d0f4a5469b59ec0d0d6f9ec17314e2fa9ca21',
                binary_sha256=shared.digest(binary))


def acceptance(runs):
    output = {}
    for arm in ('hex', 'hybrid'):
        normalized = []
        for run in runs:
            if run['arm'] in ('control', arm):
                normalized.append(dict(run, arm='control' if run['arm'] == 'control' else 'hex'))
        # Reuse the original predeclared quality, latency and work gates.
        output[arm] = original.compare(normalized)
    return output


def audit_hints(directory, oracle):
    path = directory / 'hybrid-live-hints.jsonl'
    if not path.exists():
        raise ValueError('Missing live hybrid hint trace')
    observations = [json.loads(line) for line in path.read_text().splitlines()]
    session = next((directory / 'sessions').iterdir())
    result = {}
    for source in ('microphone', 'system'):
        observed = [h for h in observations if h['source'] == source]
        independent = original.cuts(oracle, session / f'{source}.pcm', source)
        if [h['end_frame'] for h in observed] != [h['end_frame'] for h in independent]:
            raise ValueError('Hybrid hints differ from independent retained-PCM replay')
        for expected, actual in zip(independent, observed):
            if not expected['available_at_frame'] <= actual['available_at_frame'] <= expected['available_at_frame'] + 1600:
                raise ValueError('Hybrid hint escaped causal 100-ms delivery bound')
        result[source] = dict(hint_count=len(observed), live_hints_match_independent_oracle=True)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arm in ARMS:
        parser.add_argument('--' + arm, type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--speaker-model-dir', type=Path, required=True)
    parser.add_argument('--model', default='parakeet-ultra')
    parser.add_argument('--case', choices=(*shared.CASES, *shared.EXTRA_CASES), action='append')
    parser.add_argument('--resume', action='store_true')
    args = parser.parse_args()
    original.verify_upstream()
    shared.require_speaker_cache(args.speaker_model_dir)
    cases = args.case or [*shared.CASES, 'three-voices']
    voices = shared.sources(third_voice='three-voices' in cases)
    binaries = {arm: getattr(args, arm).resolve() for arm in ARMS}
    sources = {arm: frozen_payload(binaries[arm], arm) for arm in ('control', 'hex')}
    sources['hybrid'] = json.loads((binaries['hybrid'].parent / 'provenance.json').read_text())
    expected = provenance(binaries['hybrid'], binaries['hybrid'].parent / 'FastTranscriptSpeakers',
                          original.HERE / 'hybrid.patch')
    if sources['hybrid'] != expected:
        raise ValueError('Hybrid source/binary fingerprint changed')
    speakers = {arm: shared.digest(binary.parent / 'FastTranscriptSpeakers') for arm, binary in binaries.items()}
    if len(set(speakers.values())) != 1:
        raise ValueError('All arms require the identical private speaker worker')
    configuration = dict(cases=cases, model=args.model, sources=sources, speaker_sha256=speakers,
                         upstream=original.verify_upstream(), order='cyclic rotation by case',
                         measurement_driver_sha256=shared.digest(ROOT / 'scripts/benchmark_meeting_pipeline.py'),
                         hybrid_driver_sha256=shared.digest(Path(__file__)))
    output = args.output_dir.resolve()
    output.mkdir(parents=True, exist_ok=args.resume)
    oracle = original.build_oracle(output / 'hex-oracle')
    hint_oracle = original.build_oracle(output / 'hybrid-oracle', hybrid=True)
    path = output / 'report.json'
    if args.resume:
        report = json.loads(path.read_text())
        if report['configuration'] != configuration:
            raise ValueError('Resume would mix different trial sources or configuration')
    else:
        report = dict(protocol='hybrid-boundary-hints-v1', configuration=configuration,
                      machine=subprocess.check_output(['sysctl', '-n', 'machdep.cpu.brand_string'], text=True).strip(),
                      architecture=platform.machine(), macos=platform.mac_ver()[0],
                      scope='Three fresh paced arms inside the same canonical pipeline; no capture devices',
                      timing_scope='Fresh processes, downloaded models cached, OS filesystem cache uncontrolled; setup/builds excluded; runtime initialization included; warm calls retain loaded model',
                      sampling_scope='One observation per arm/case, cyclic order; controlled regression evidence, not statistical speedup/general meeting accuracy',
                      normalization_scope='Identical input WAVs, unchanged capture clock alignment; cuts/hints independently replayed on actual retained PCM',
                      complete=False, runs=[])
        path.write_text(json.dumps(report, indent=2) + '\n')
    for index, case in enumerate(cases):
        order = ARMS[index % 3:] + ARMS[:index % 3]
        for arm in order:
            if any(r['case'] == case and r['arm'] == arm for r in report['runs']):
                continue
            directory = output / arm / f'{case}-1'
            reference = shared.prepare_case(directory, case, voices)
            plan = original.make_plan(oracle, directory)
            extra = {}
            if arm == 'hex':
                extra = dict(FSCRIPT_MEETING_HEX_CHUNKS='1', FSCRIPT_MEETING_HEX_CUT_TRACE=str(directory / 'hex-live-cuts.jsonl'))
            elif arm == 'hybrid':
                extra = dict(FSCRIPT_MEETING_HYBRID_HINTS='1', FSCRIPT_MEETING_HYBRID_TRACE=str(directory / 'hybrid-live-hints.jsonl'))
            print(f'Running {case}/{arm}: {reference["frames"] / 16000:.1f}s', flush=True)
            metrics = shared.run_case(binaries[arm], directory, reference, args.model,
                                      args.speaker_model_dir.resolve(), extra_environment=extra)
            metrics.update(arm=arm, repetition=1, run_directory=str(directory),
                           source_audio=original.retained_audio_audit(directory, reference, oracle),
                           plan_sha256=shared.digest(plan), reference_sha256=shared.digest(directory / 'reference.json'))
            if arm == 'hybrid':
                metrics['hint_audit'] = audit_hints(directory, hint_oracle)
            report['runs'].append(metrics)
            report['acceptance'] = acceptance(report['runs'])
            path.write_text(json.dumps(report, indent=2) + '\n')
            print(json.dumps({k: metrics[k] for k in ('case', 'arm', 'word_errors', 'speaker_word_errors', 'cold_process_to_first_text_s', 'asr_calls', 'asr_input_seconds')}), flush=True)
    for metrics in report['runs']:
        if 'isolated_speaker_work' not in metrics:
            metrics['isolated_speaker_work'] = shared.measure_speaker_work(
                binaries[metrics['arm']].parent / 'FastTranscriptSpeakers', args.speaker_model_dir.resolve(),
                Path(metrics['run_directory']))
            path.write_text(json.dumps(report, indent=2) + '\n')
    report['complete'] = True
    path.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({arm: {k: data[k] for k in ('passed','failed')} for arm,data in report['acceptance'].items()}), flush=True)


if __name__ == '__main__':
    main()
