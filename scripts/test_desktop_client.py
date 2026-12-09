#!/usr/bin/env python3
"""Test the native process client against real fscript/FFmpeg and a fixture ASR worker."""
import argparse
import json
import os
import platform
from pathlib import Path
import shutil
import subprocess
import sys
import time
import wave
import uuid

from macos_metadata import check_cli_permissions

ROOT = Path(__file__).resolve().parents[1]



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', type=Path, default=ROOT / 'target/debug/fscript')
    args = parser.parse_args()
    binary = args.binary.resolve()
    if not binary.is_file():
        parser.error('build fscript with cargo build first, or pass --binary')
    check_cli_permissions(binary, ROOT / "resources/fscript-Info.plist")
    os.environ['FSCRIPT_TEST_BINARY'] = str(binary)
    sys.path.insert(0, str(ROOT))
    from tests.test_streaming_cli import StreamingCLI

    StreamingCLI.setUpClass()
    fixture = StreamingCLI()
    fixture.setUp()
    worker = fixture.root / 'worker'
    worker.write_text(worker.read_text().replace(
        '    if os.environ.get("STREAM_HANG_WORKER"): time.sleep(60)',
        '    if os.environ.get("STREAM_REQUEST_LOG"):\n        with open(os.environ["STREAM_REQUEST_LOG"], "a") as log: log.write("request\\n")\n    if os.environ.get("STREAM_HANG_WORKER"): time.sleep(60)'))
    meeting_fixture = None
    try:
        # Compile the opt-in GUI acceptance fixtures without launching or granting them access.
        for name in ('PasteTarget', 'NativePasteCheck'):
            subprocess.run(['swiftc', str(ROOT / 'tests/fixtures' / (name + '.swift')),
                            '-target', platform.machine() + '-apple-macosx14.0',
                            '-o', str(fixture.root / name)], check=True)
        # Invalid acceptance specs fail before checking a grant or posting keys.
        for positive, error in [(None, 'at least one asserted positive'), (True, 'receiver is not ready')]:
            specification = fixture.root / 'invalid-paste-spec.json'
            report = fixture.root / 'invalid-paste-report.json'
            specification.write_text(json.dumps(dict(targetPid=1, observations=str(fixture.root / 'missing-receiver'),
                                                     report=str(report), cases=[dict(name='validation', binary='/missing/fscript',
                                                                                   transcript='/missing/transcript', expectedInsertion=positive)])))
            result = subprocess.run([str(fixture.root / 'NativePasteCheck'), str(specification)], capture_output=True, timeout=10)
            if result.returncode == 0 or error not in json.loads(report.read_text())['error']:
                raise AssertionError('Invalid native paste acceptance specification was not rejected correctly')
        source = fixture.root / 'speech é 🦀 # %.wav'
        shutil.copyfile(fixture.fixture.source, source)
        expected = fixture.fixture.run_cli(source, '--chunk', '2.5', '--overlap', '0.5')
        batch = fixture.root / 'batch.json'
        batch.write_text(json.dumps(expected), encoding='utf-8')
        capture = fixture.root / 'capture.wav'
        with wave.open(str(source), 'rb') as reader, wave.open(str(capture), 'wb') as writer:
            writer.setparams(reader.getparams())
            writer.writeframes(reader.readframes(reader.getframerate()))
        recording_batch = fixture.root / 'recording-batch.json'
        recording_batch.write_text(json.dumps(fixture.fixture.run_cli(capture)), encoding='utf-8')
        environment = dict(fixture.env, FSCRIPT_DESKTOP_TEST_PYTHON=sys.executable,
                           FSCRIPT_APP_PREFERENCES_SUITE="com.brenorb.FastTranscript.NativeTests." + uuid.uuid4().hex,
                           FSCRIPT_APP_DATA_DIR=str(fixture.root / "desktop-data"), FSCRIPT_CAPTURE_TEST_WAV=str(capture), FSCRIPT_SYSTEM_CAPTURE_TEST_WAV=str(source), FSCRIPT_DESKTOP_TEST_CAPTURE=str(capture),
                           FSCRIPT_DESKTOP_TEST_RECORDING_BATCH=str(recording_batch), FSCRIPT_DESKTOP_TEST_CLI=str(binary),
                           FSCRIPT_DESKTOP_TEST_SOURCE=str(source),
                           FSCRIPT_DESKTOP_TEST_BATCH=str(batch))
        from tests.test_meeting_speakers_cli import MeetingSpeakersCLI
        MeetingSpeakersCLI.setUpClass()
        meeting_fixture = MeetingSpeakersCLI()
        meeting_fixture.setUp()
        speaker = meeting_fixture.root / 'speaker worker'
        speaker.write_text(speaker.read_text().replace('processed_frames=position,',
            'processed_frames=position,confirmed_frames=position,'))
        process = meeting_fixture.meeting.spawn('--control')
        ready = meeting_fixture.meeting.event(process)
        assert ready['data']['requires_start'] is True
        process.stdin.write(b'{"action":"start"}\n'); process.stdin.flush()
        from scripts.meeting_observer import MeetingObserver
        observer = MeetingObserver(include_timeline=True)
        prefix = [ready]
        deadline = time.monotonic() + 15
        while True:
            remaining = deadline - time.monotonic()
            assert remaining > 0, 'both canonical sources did not publish live words'
            event = meeting_fixture.meeting.event(process, timeout=remaining)
            prefix.append(event)
            observed = observer.consume(event)
            if (event['type'] == 'update' and observed['data']['conversation']['text']
                    and {record['source_id'] for record in observed['data']['timeline']['records']} == {'microphone', 'system'}):
                break
        process.stdin.write(b'{"action":"stop"}\n'); process.stdin.flush()
        events = meeting_fixture.meeting.finish(process, prefix)
        meeting_events = fixture.root / 'canonical-meeting-events.jsonl'
        meeting_events.write_text(''.join(json.dumps(event, ensure_ascii=False) + '\n' for event in events))
        environment['FSCRIPT_DESKTOP_TEST_MEETING_EVENTS'] = str(meeting_events)
        saved = meeting_fixture.meeting.finish(meeting_fixture.meeting.replay(Path(events[-1]['data']['directory'])))
        assert any(event['type'] == 'update' for event in saved), 'saved replay did not exercise incremental progress'
        saved_events = fixture.root / 'canonical-saved-meeting-events.jsonl'
        saved_events.write_text(''.join(json.dumps(event, ensure_ascii=False) + '\n' for event in saved))
        environment['FSCRIPT_DESKTOP_TEST_SAVED_MEETING_EVENTS'] = str(saved_events)
        if screenshots := os.environ.get('FSCRIPT_DESKTOP_SCREENSHOTS'):
            environment['FSCRIPT_DESKTOP_SCREENSHOTS'] = screenshots
        subprocess.run(['swift', 'test', '--package-path', str(ROOT / 'desktop'),
                        '--scratch-path', str(ROOT / 'target/desktop-build')],
                       env=environment, check=True)
    finally:
        if meeting_fixture is not None:
            meeting_fixture.doCleanups()
        fixture.doCleanups()


if __name__ == '__main__':
    main()
