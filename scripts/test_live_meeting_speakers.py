#!/usr/bin/env python3
"""Full CLI/local-model acceptance on public A/B/A/B WAV arrival fixtures."""
import argparse
import array
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[1]
if not __package__:
    sys.path.insert(0, str(ROOT))
from scripts.test_live_speakers import fixture_audio, dominant
from scripts.meeting_observer import MeetingObserver


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', type=Path, required=True)
    parser.add_argument('--speakers-binary', type=Path, help='Development override; omit to test packaged default discovery')
    parser.add_argument('--model-dir', type=Path, required=True)
    parser.add_argument('--speech-model', default='parakeet-v3-int8')
    parser.add_argument('--report', type=Path, required=True)
    args = parser.parse_args()
    root = Path(tempfile.mkdtemp(prefix='fscript-meeting-speakers-', dir='/tmp'))
    print(json.dumps({'acceptance_root': str(root)}), flush=True)
    source = root / 'public-two-voices.wav'
    pcm = array.array('h', (round(sample * 32768) for sample in fixture_audio()))
    if sys.byteorder != 'little': pcm.byteswap()
    with wave.open(str(source), 'wb') as audio:
        audio.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
        audio.writeframes(pcm.tobytes())
    env = {k: v for k, v in os.environ.items() if not k.startswith('FSCRIPT_')}
    env.update(FSCRIPT_CAPTURE_TEST_WAV=str(source), FSCRIPT_SYSTEM_CAPTURE_TEST_WAV=str(source),
               FSCRIPT_MEETING_SPEAKERS_MODEL_DIR=str(args.model_dir.resolve()),
               FSCRIPT_CONFIG_FILE=str(root / 'config.json'),
               FSCRIPT_MEETING_CONFIG_FILE=str(root / 'meeting-config.json'),
               FSCRIPT_CALENDAR_CONFIG_FILE=str(root / 'calendar-config.json'))
    if args.speakers_binary:
        env['FSCRIPT_MEETING_SPEAKERS_BINARY'] = str(args.speakers_binary.resolve())
    binary = str(args.binary.absolute())
    with (root / 'events.jsonl').open('w') as out, (root / 'stderr.log').open('w') as err:
        run = subprocess.run([binary, 'meeting', '--json', '--duration', '28', '--model', args.speech_model,
                              '--output-dir', str(root / 'meetings')], env=env, stdout=out, stderr=err, timeout=150)
    assert run.returncode == 0, (root / 'stderr.log').read_text()
    observer = MeetingObserver()
    events = [observer.consume(json.loads(line)) for line in (root / 'events.jsonl').read_text().splitlines()]
    assert events[-1]['type'] == 'completed'
    saved = next(i for i, event in enumerate(events) if event['type'] == 'saved')
    live = [e for e in events[:saved] if e['type'] == 'update']
    assert any(len({s.get('speaker') for s in e['data']['conversation']['segments']} - {None}) == 2 for e in live)
    result = events[-1]['data']['result']
    reading = result['conversation']['segments']
    identities = [dominant(reading, start, end) for start, end in [(0, 6), (7, 13), (14, 20), (21, 27)]]
    assert identities[0] == identities[2] and identities[1] == identities[3] and identities[0] != identities[1], identities
    assert result['speaker_diarization']['detected_speaker_count'] == 2
    # Independently transcribe each actual nonzero canonical input interval.
    directory = Path(events[-1]['data']['directory'])
    checked = zeros = 0
    for record in result['timeline']['records']:
        name = record['source_id'] + '.pcm'
        first, last = record['input_start_frame'], record['core_end_frame']
        pcm = (directory / name).read_bytes()[first * 2:last * 2]
        if not any(pcm):
            assert not record['cues'], record['id']
            zeros += 1
            continue
        source_wav = root / (record['id'].replace(':', '-') + '.wav')
        with wave.open(str(source_wav), 'wb') as audio:
            audio.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
            audio.writeframes(pcm)
        batch_run = subprocess.run([binary, str(source_wav), '--model', args.speech_model, '--json', '--stdout',
                                    '--raw', '--no-diarization', '--chunk', '30', '--overlap', '0'],
                                   env=env, capture_output=True, text=True, timeout=60)
        assert batch_run.returncode == 0, batch_run.stderr
        batch = json.loads(batch_run.stdout)
        actual = [cue['text'] for cue in record['cues']]
        expected = [cue['text'] for cue in batch.get('segments') or []]
        assert actual == expected, (record['id'], actual, expected)
        checked += 1
    assert checked > 0
    # Reopening and exports use the same labeled conversation without ASR.
    document = events[-1]['data']['output_path']
    exported = subprocess.run([binary, 'export', document, '--format', 'speakers', '--stdout'],
                              env=env, capture_output=True, text=True, timeout=10)
    assert exported.returncode == 0, exported.stderr
    assert all(label in exported.stdout for label in identities)
    report = dict(root=str(root), capture_devices_opened=False, audio_seconds=28,
                  worker_selection='explicit development override' if args.speakers_binary else 'packaged adjacent worker',
                  speech_model=result['model'], speaker_backend=result['speaker_diarization'],
                  voice_order=identities, live_updates=len(live),
                  canonical_inputs_match_independent_file_inference=True,
                  checked_nonzero_inputs=checked, verified_zero_inputs=zeros, labeled_export=True)
    args.report.write_text(json.dumps(report, indent=2) + '\n')
    print(f'Passed: full CLI A/B/A/B, live labels before Stop, canonical input agreement, labeled export ({root})')


if __name__ == '__main__':
    main()
