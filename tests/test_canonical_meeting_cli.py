"""Candidate schedule process gates; devices and model inference are fixtures."""
import hashlib
import json
from pathlib import Path
import subprocess

import pytest

from tests import test_meeting_speakers_cli as fixtures


@pytest.fixture
def session():
    fixtures.MeetingSpeakersCLI.setUpClass()
    case = fixtures.MeetingSpeakersCLI()
    case.setUp()
    case.env['FSCRIPT_MEETING_PIPELINE'] = 'canonical'
    case.env['FSCRIPT_INFERENCE_TRACE'] = str(case.root / 'trace.jsonl')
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
    assert {s.get('speaker') for s in result['conversation']['segments']} == {'Speaker 1', 'Speaker 2'}
    directory = Path(events[-1]['data']['directory'])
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
    exported = subprocess.run([meeting.command()[0], 'export', str(directory / 'transcript.json'),
                               '--format', 'plain', '--stdout'], env=session.env,
                              capture_output=True, check=True, timeout=5)
    assert exported.stdout.decode().strip() == result['conversation']['text']


def test_failed_speaker_worker_preserves_capture_and_uses_the_same_unlabeled_schedule(session):
    fixtures.MeetingSpeakersCLI.test_worker_failure_does_not_interrupt_transcription_or_capture(session)


def test_cancellation_still_interrupts_owned_inference_after_audio_is_saved(session):
    session.meeting.test_cancel_after_audio_saved_interrupts_a_blocked_final_inference()
