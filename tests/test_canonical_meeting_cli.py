"""Candidate schedule process gates; devices and model inference are fixtures."""
import hashlib
import json
import os
import selectors
from pathlib import Path
import subprocess
import time
import wave

import pytest

from tests import test_meeting_speakers_cli as fixtures
from tests import test_agent_notes_cli as agent_fixtures
from scripts.meeting_observer import MeetingObserver


@pytest.fixture
def session():
    fixtures.MeetingSpeakersCLI.setUpClass()
    case = fixtures.MeetingSpeakersCLI()
    case.setUp()
    worker = case.root / 'speaker worker'
    worker.write_text(worker.read_text().replace('processed_frames=position,',
                                                 'processed_frames=position,confirmed_frames=position,'))
    case.env['FSCRIPT_MEETING_PIPELINE'] = 'canonical'
    case.env['FSCRIPT_INFERENCE_TRACE'] = str(case.root / 'trace.jsonl')
    original_event, original_finish = case.meeting.event, case.meeting.finish
    observers = {}

    def observe(process, event):
        if event['type'] == 'update':
            assert not {'text', 'segments', 'conversation', 'timeline'} & event['data'].keys(), 'full transcript leaked into an incremental live update'
        return observers.setdefault(process.pid, MeetingObserver(include_timeline=True)).consume(event)

    def event(process, timeout=8):
        return observe(process, original_event(process, timeout))

    def finish(process, prefix=(), status=0):
        result = original_finish(process, prefix, status)
        observer = observers.setdefault(process.pid, MeetingObserver(include_timeline=True))
        return [item if item['sequence'] <= observer.sequence else observe(process, item) for item in result]

    case.meeting.event, case.meeting.finish = event, finish

    try:
        yield case
    finally:
        case.doCleanups()


@pytest.fixture
def notes_agent(session):
    case = agent_fixtures.AgentNotesCLI()
    case.setUp()
    for key in ('FSCRIPT_AGENT_PATH', 'FSCRIPT_NOTES_CONFIG_FILE', 'NOTES_FIXTURE_LOG', 'NOTES_FIXTURE_RESPONSE'):
        session.env[key] = case.env[key]
    try:
        yield case
    finally:
        case.doCleanups()


def test_one_schedule_produces_channel_evidence_reading_export_and_saved_replay(session):
    meeting = session.meeting
    events = meeting.finish(meeting.spawn('--duration', '5'))
    result = events[-1]['data']['result']
    assert result['chunk_seconds'] == 8
    assert result['preview_transcribe_seconds'] == 0
    timeline = result['timeline']
    assert timeline['version'] == 1 and timeline['sample_rate'] == 16000
    assert timeline['source_frames'] == dict(zip(('microphone', 'system'), result['meeting']['track_frames']))
    assert {r['source_id'] for r in timeline['records']} == {'microphone', 'system'}
    assert {r['speaker_id'] for r in timeline['records']} == {1, 2}
    assert all(r['state'] == 'committed' for r in timeline['records'])
    assert len({r['id'] for r in timeline['records']}) == len(timeline['records'])
    assert all('speaker' not in cue for r in timeline['records'] for cue in r['cues'])
    known = {}
    revision = 0
    for event in events:
        snapshot = event['data'].get('timeline') if event['type'] == 'update' else None
        if snapshot is None:
            continue
        assert snapshot['revision'] >= revision
        changes = event['data']['timeline_changes']
        assert changes['version'] == 1 and changes['base_revision'] == revision
        assert changes['revision'] == snapshot['revision']
        assert changes['source_frames'] == snapshot['source_frames']
        revision = snapshot['revision']
        for record in snapshot['records']:
            old = known.get(record['id'])
            if old:
                assert record['source_id'] == old['source_id']
                assert record['core_start_frame'] == old['core_start_frame']
                assert record['revision'] >= old['revision']
                if old['state'] == 'committed':
                    assert record['cues'] == old['cues']
                    assert record['state'] == 'committed'
            known[record['id']] = record
    final_edits = events[-1]['data']['reading_changes']
    assert final_edits['base_revision'] == revision
    previous = next(e['data']['conversation'] for e in reversed(events) if e['type'] == 'update')
    final_segments = MeetingObserver.splice(previous['segments'], final_edits['segments'])
    final_paragraphs = MeetingObserver.splice(previous['paragraphs'], final_edits['paragraphs'])
    assert result['conversation'] == dict(text='\n\n'.join(p['text'] for p in final_paragraphs),
                                          segments=final_segments, paragraphs=final_paragraphs)
    assert {s.get('speaker') for s in result['conversation']['segments']} == {'Speaker 1', 'Speaker 2'}
    directory = Path(events[-1]['data']['directory'])
    for record in timeline['records']:
        audio = (directory / (record['source_id'] + '.pcm')).read_bytes()
        first, last = record['input_start_frame'], record['core_end_frame']
        expected = hashlib.sha256(audio[2 * first:2 * last]).hexdigest()
        assert all(cue['text'] == expected for cue in record['cues'])
    for label, name in [('Microphone', 'microphone.pcm'), ('System', 'system.pcm')]:
        audio = (directory / name).read_bytes()
        source = [s for s in result['segments'] if s['speaker'] == label]
        assert len(source) == 2
        for segment in source:
            start, end = round(segment['start_s'] * 16000), round(segment['end_s'] * 16000)
            assert segment['text'] == hashlib.sha256(audio[2 * start:2 * end]).hexdigest()
    calls = [json.loads(line) for line in (session.root / 'trace.jsonl').read_text().splitlines()]
    assert len(calls) == len(result['chunks'])
    assert sum(c['elapsed_seconds'] for c in calls) == pytest.approx(result['transcribe_seconds'])
    assert len({c['process_id'] for c in calls}) == 1
    replay = meeting.finish(meeting.replay(directory))[-1]['data']['result']
    assert replay['segments'] == result['segments']
    assert replay['conversation'] == result['conversation']
    semantic = lambda records: [{k: v for k, v in r.items() if k != 'revision'} for r in records]
    assert semantic(replay['timeline']['records']) == semantic(timeline['records'])
    exported = subprocess.run([meeting.command()[0], 'export', str(directory / 'transcript.json'),
                               '--format', 'plain', '--stdout'], env=session.env,
                              capture_output=True, check=True, timeout=5)
    assert exported.stdout.decode().strip() == result['conversation']['text']
    full = subprocess.run([meeting.command()[0], 'export', str(directory / 'transcript.json'),
                           '--format', 'json', '--stdout'], env=session.env, capture_output=True, check=True, timeout=5)
    independent = json.loads(full.stdout)
    assert independent['conversation'] == result['conversation']
    assert independent['text'] == result['text']
    assert independent['segments'] == result['segments']


def test_failed_speaker_worker_preserves_capture_and_uses_the_same_unlabeled_schedule(session):
    fixtures.MeetingSpeakersCLI.test_worker_failure_does_not_interrupt_transcription_or_capture(session)


def test_cancellation_still_interrupts_owned_inference_after_audio_is_saved(session):
    session.meeting.test_cancel_after_audio_saved_interrupts_a_blocked_final_inference()


def test_slow_speaker_detection_cannot_freeze_the_reading_tail(session):
    session.env['SPEAKER_HANG'] = '1'
    ongoing = session.root / 'ongoing.wav'
    with wave.open(str(session.meeting.remote), 'rb') as audio:
        parameters, pcm = audio.getparams(), audio.readframes(audio.getnframes())
    with wave.open(str(ongoing), 'wb') as audio:
        audio.setparams(parameters)
        audio.writeframes(pcm * 2)
    session.env.update(FSCRIPT_CAPTURE_TEST_WAV=str(ongoing), FSCRIPT_SYSTEM_CAPTURE_TEST_WAV=str(ongoing))
    process = session.meeting.spawn('--control')
    prefix = [session.meeting.event(process)]
    process.stdin.write(b'{"action":"start"}\n'); process.stdin.flush()
    # Detection supplies no confirmations. The same speech schedule must still
    # advance beyond its initial eight-second draft before Stop or timeout.
    deadline = time.monotonic() + 16
    while True:
        remaining = deadline - time.monotonic()
        assert remaining > 0, 'speech froze while optional speaker detection stalled'
        event = session.meeting.event(process, timeout=remaining)
        prefix.append(event)
        if event['type'] == 'update':
            segments = event['data']['conversation']['segments']
            if any(s['end_s'] > 9 for s in segments):
                assert all(s.get('speaker') is None for s in segments)
                break
    process.stdin.write(b'{"action":"cancel"}\n'); process.stdin.flush()
    events = session.meeting.finish(process, prefix)
    assert events[-1]['type'] == 'cancelled'


@pytest.mark.parametrize('cursor', ['position+1', '0 if position>16000 else position'])
def test_invalid_speaker_confirmation_degrades_labels_without_losing_audio(session, cursor):
    worker = session.root / 'speaker worker'
    worker.write_text(worker.read_text().replace('confirmed_frames=position,', f'confirmed_frames=({cursor}),'))
    events = session.meeting.finish(session.meeting.spawn('--duration', '3'))
    assert events[-1]['type'] == 'completed'
    assert any(e['type'] == 'speaker_status' and e['data']['state'] == 'unavailable' for e in events)
    assert all(n > 2 * 16000 for n in events[-1]['data']['result']['meeting']['track_frames'])


def test_fast_saved_audio_does_not_mistake_healthy_speaker_progress_for_a_stall(session):
    worker = session.root / 'speaker worker'
    worker.write_text(worker.read_text().replace('    request=json.loads(line)',
                                                '    time.sleep(.05)\n    request=json.loads(line)'))
    saved = session.meeting.saved_fixture(frames=(19 * 16000, 19 * 16000), state='stopped')
    result = session.meeting.finish(session.meeting.replay(saved))[-1]['data']['result']
    segments = result['conversation']['segments']
    assert {s.get('speaker') for s in segments} == {'Speaker 1', 'Speaker 2'}
    assert all(s.get('speaker') is not None for s in segments)


def test_timeline_retains_recognition_evidence_and_the_reading_cleanup_policy(session):
    worker = session.root / 'worker'
    original = 'text = hashlib.sha256(audio.readframes(audio.getnframes())).hexdigest()'
    worker.write_text(worker.read_text().replace(original, 'text = "yes " * 8 + "done."'))
    events = session.meeting.finish(session.meeting.spawn('--duration', '3'))
    result = events[-1]['data']['result']
    assert result['timeline']['clean_output'] is True
    assert any('yes ' * 8 in cue['text'] for r in result['timeline']['records'] for cue in r['cues'])
    assert 'yes yes yes' not in result['conversation']['text']


def test_export_and_notes_use_timeline_when_cached_reading_fields_are_stale(session, notes_agent):
    saved = session.meeting.saved_fixture(frames=(16000, 16000), state='stopped')
    result = session.meeting.finish(session.meeting.replay(saved))[-1]['data']['result']
    for record in result['timeline']['records']:
        for cue in record['cues']:
            cue['text'] = 'Authoritative evidence changed after the cached reading.'
    result['text'] = 'stale top-level text'
    result['segments'] = []
    result['conversation'] = dict(text='stale conversation', segments=[], paragraphs=[])
    document = session.root / 'authoritative.json'
    document.write_text(json.dumps(result))
    binary = session.meeting.command()[0]
    exported = subprocess.run([binary, 'export', str(document), '--format', 'json', '--stdout'],
                              env=session.env, capture_output=True, check=True, timeout=5)
    rendered = json.loads(exported.stdout)
    assert 'Authoritative evidence changed' in rendered['conversation']['text']
    assert 'stale' not in rendered['conversation']['text']
    notes = subprocess.run([binary, 'notes', str(document), '--agent', 'codex', '--stdout'],
                           env=session.env, capture_output=True, timeout=5)
    assert notes.returncode == 0, notes.stderr
    prompt = json.loads(notes_agent.log.read_text())['prompt']
    assert 'Authoritative evidence changed' in prompt
    assert 'stale' not in prompt


def test_export_respects_raw_policy_and_rejects_invalid_canonical_records(session, notes_agent):
    saved = session.meeting.saved_fixture(frames=(16000, 16000), state='stopped')
    result = session.meeting.finish(session.meeting.replay(saved))[-1]['data']['result']
    result['timeline']['clean_output'] = False
    for record in result['timeline']['records']:
        for cue in record['cues']:
            cue['text'] = 'yes ' * 8 + 'done.'
    document = session.root / 'raw-policy.json'
    document.write_text(json.dumps(result))
    binary = session.meeting.command()[0]
    exported = subprocess.run([binary, 'export', str(document), '--format', 'plain', '--stdout'],
                              env=session.env, capture_output=True, check=True, timeout=5)
    assert b'yes yes yes' in exported.stdout
    result['timeline']['records'][0]['id'] = 'invalid-source:0'
    document.write_text(json.dumps(result))
    for command in [('export', '--format', 'plain', '--stdout'), ('notes', '--agent', 'codex', '--stdout')]:
        invalid = subprocess.run([binary, command[0], str(document), *command[1:]],
                                 env=session.env, capture_output=True, timeout=5)
        assert invalid.returncode != 0
        assert not invalid.stdout
    assert not notes_agent.log.exists(), 'invalid canonical input must not reach an agent'


def test_delayed_identity_updates_existing_live_records_without_recognition(session):
    ongoing = session.root / 'three-seconds.wav'
    with wave.open(str(session.meeting.fixture.source), 'rb') as audio:
        parameters, pcm = audio.getparams(), audio.readframes(3 * 16000)
    with wave.open(str(ongoing), 'wb') as audio:
        audio.setparams(parameters)
        audio.writeframes(pcm)
    session.env.update(FSCRIPT_CAPTURE_TEST_WAV=str(ongoing), FSCRIPT_SYSTEM_CAPTURE_TEST_WAV=str(ongoing))
    release = session.root / 'release-speaker-labels'
    session.env['SPEAKER_LABEL_RELEASE'] = str(release)
    worker = session.root / 'speaker worker'
    code = worker.read_text().replace('position=0', 'while not os.path.exists(os.environ["SPEAKER_LABEL_RELEASE"]): time.sleep(.01)\nposition=0')
    code = code.replace('end_s=min(2,duration)', 'end_s=duration')
    code = code.replace("    if duration>2: turns.append(dict(start_s=2,end_s=duration,speaker='Speaker 2'))\n", '')
    worker.write_text(code)
    process = session.meeting.spawn('--control')
    prefix = [session.meeting.event(process)]
    process.stdin.write(b'{"action":"start"}\n'); process.stdin.flush()
    while True:
        event = session.meeting.event(process)
        prefix.append(event)
        if (event['type'] == 'update' and event['data']['conversation']['text']
                and {r['source_id'] for r in event['data']['timeline']['records']} == {'microphone', 'system'}):
            first = event['data']['timeline']
            break
    assert all(r['speaker_id'] is None for r in first['records'])
    calls = (session.root / 'trace.jsonl').read_text().splitlines()
    # Both sources have recognized their opening. Three seconds of fixture audio
    # cannot reach the next four-second recognition window; release metadata only.
    release.touch()
    deadline = time.monotonic() + 6
    while True:
        remaining = deadline - time.monotonic()
        assert remaining > 0, 'identity did not update the existing live words'
        event = session.meeting.event(process, timeout=remaining)
        prefix.append(event)
        if event['type'] == 'update' and any(r['speaker_id'] == 1 for r in event['data']['timeline']['records']):
            labeled = event['data']['timeline']
            break
    assert labeled['revision'] > first['revision']
    assert {r['id']: r['cues'] for r in labeled['records']} == {r['id']: r['cues'] for r in first['records']}
    assert (session.root / 'trace.jsonl').read_text().splitlines() == calls
    process.stdin.write(b'{"action":"cancel"}\n'); process.stdin.flush()
    assert session.meeting.finish(process, prefix)[-1]['type'] == 'cancelled'


def test_periodic_reading_checkpoints_keep_live_updates_and_final_output_current(session):
    events = session.meeting.finish(session.meeting.spawn('--duration', '9'))
    updates = [e['data'] for e in events if e['type'] == 'update']
    revisions = [u['timeline']['revision'] for u in updates]
    checkpoints = [u['checkpoint_revision'] for u in updates]
    assert checkpoints == sorted(checkpoints)
    assert all(saved <= current for saved, current in zip(checkpoints, revisions))
    assert any(saved < current for saved, current in zip(checkpoints, revisions)), 'each live change still rewrites the full checkpoint'
    assert len(set(checkpoints)) >= 2, 'the first reading checkpoint was never refreshed'
    directory = Path(events[-1]['data']['directory'])
    partial = json.loads((directory / 'transcript.partial.json').read_text())
    final = json.loads((directory / 'transcript.json').read_text())
    assert partial['timeline']['revision'] == checkpoints[-1]
    assert final == events[-1]['data']['result']
    assert final['timeline']['revision'] >= checkpoints[-1]
    assert all(r['state'] == 'committed' for r in final['timeline']['records'])
    assert final['meeting']['track_frames'] == list(final['timeline']['source_frames'].values())



def test_plain_meeting_shows_live_words_before_stop_and_final_tail_on_stderr(session):
    command = [part for part in session.meeting.command('--duration', '5') if part != '--json']
    process = subprocess.Popen(command, env=session.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
    session.meeting.addCleanup(session.meeting.stop, process)
    observed = bytearray()
    deadline = time.monotonic() + 8
    with selectors.DefaultSelector() as selector:
        selector.register(process.stderr, selectors.EVENT_READ)
        while b'[live]' not in observed:
            remaining = deadline - time.monotonic()
            assert remaining > 0, 'plain CLI did not show live text'
            assert selector.select(remaining), 'plain CLI did not show live text'
            chunk = os.read(process.stderr.fileno(), 65536)
            assert chunk, observed.decode()
            observed.extend(chunk)
    assert process.poll() is None, 'live words arrived only after the meeting ended'
    stdout, stderr = process.communicate(timeout=15)
    assert process.returncode == 0, stderr.decode()
    observed.extend(stderr)
    document = Path(stdout.decode().strip())
    result = json.loads(document.read_text())
    assert b'[final]' in observed
    assert b'\x1b' not in observed
    assert result['conversation']['segments'][-1]['text'].encode() in observed
    assert document.name == 'transcript.json', 'stdout must contain only the final document path'


def test_quiet_plain_meeting_preserves_stdout_path_without_live_diagnostics(session):
    command = [part for part in session.meeting.command('--duration', '3', '--quiet') if part != '--json']
    completed = subprocess.run(command, env=session.env, capture_output=True, timeout=15)
    assert completed.returncode == 0, completed.stderr.decode()
    assert completed.stderr == b''
    assert Path(completed.stdout.decode().strip()).is_file()
