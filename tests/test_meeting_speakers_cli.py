"""Owned speaker-process E2E. Model identity quality has separate real-model gates."""
import hashlib
import json
from pathlib import Path
import subprocess
import shutil
import sys
import time
import unittest

from tests import test_meeting_cli as meeting_tests

WORKER = r'''#!/usr/bin/env python3
import json, os, sys, time
with open(os.environ['SPEAKER_PROCESS_LOG'], 'a') as log: log.write(str(os.getpid()) + '\n')
print(json.dumps(dict(version=1, type='ready', input_sample_rate=16000, system_only=bool(os.environ.get('SYSTEM_ONLY')))), flush=True)
if os.environ.get('SPEAKER_FAIL'): raise SystemExit(3)
if os.environ.get('SPEAKER_HANG'): time.sleep(60)
position=0
for line in sys.stdin:
    request=json.loads(line)
    finish=request['action']=='finish'
    if not finish:
        if os.environ.get("SYSTEM_ONLY"):
            import struct
            with open(os.environ["SPEAKER_AUDIO_LOG"]+".pcm", "ab") as f:
                for sample in request["samples"]:
                    f.write(struct.pack("<h", round(sample * 32768)))
        assert request['start_frame']==position
        assert 0<len(request['samples'])<=16000
        with open(os.environ['SPEAKER_AUDIO_LOG'], 'a') as log: log.write(json.dumps([position,len(request['samples'])])+'\n')
        position+=len(request['samples'])
        time.sleep(float(os.environ.get('SPEAKER_DELAY', 0)))
    duration=position/16000
    turns=[dict(start_s=0,end_s=min(2,duration),speaker='Speaker 1')]
    if duration>2: turns.append(dict(start_s=2,end_s=duration,speaker='Speaker 2'))
    turns=[t for t in turns if t['end_s']>t['start_s']]
    confirmed=dict(confirmed_frames=position) if os.environ.get('SPEAKER_CONFIRM') else {}
    print(json.dumps(dict(version=1,type='completed' if finish else 'update',processed_frames=position,replace_from_s=0,turns=turns,**confirmed)), flush=True)
    if finish: break
'''


class MeetingSpeakersCLI(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        meeting_tests.MeetingCLI.setUpClass()

    def setUp(self):
        self.meeting = meeting_tests.MeetingCLI()
        self.meeting.setUp()
        self.addCleanup(self.meeting.doCleanups)
        self.root, self.env = self.meeting.root, self.meeting.env
        worker = self.root / 'speaker worker'
        worker.write_text(WORKER)
        worker.chmod(0o755)
        self.env.update(FSCRIPT_MEETING_SPEAKERS_BINARY=str(worker),
                        SPEAKER_PROCESS_LOG=str(self.root / 'speaker-pids'),
                        SPEAKER_AUDIO_LOG=str(self.root / 'speaker-reads'))

    def test_separate_system_pcm_and_local_identity(self):
        self.env["SYSTEM_ONLY"] = "1"
        process = self.meeting.spawn("--duration", 5)
        events = self.meeting.through(process, "completed")
        self.assertEqual(process.wait(timeout=5), 0, process.stderr.read().decode())
        directory = Path(events[-1]["data"]["directory"])
        self.assertEqual((self.root / "speaker-reads.pcm").read_bytes(),
                         (directory / "system.pcm").read_bytes())
        result = events[-1]["data"]["result"]
        self.assertEqual({s.get("speaker") for s in result["conversation"]["segments"]},
                         {"Microphone", "Speaker 1", "Speaker 2"})

    def test_one_owned_worker_splits_actual_audio_and_preserves_raw_channel_evidence(self):
        process = self.meeting.spawn('--duration', 5)
        events = self.meeting.through(process, 'completed')
        self.assertEqual(process.wait(timeout=5), 0, process.stderr.read().decode())
        result = events[-1]['data']['result']
        directory = Path(events[-1]['data']['directory'])
        self.assertEqual(len((self.root / 'speaker-pids').read_text().splitlines()), 1)
        requests = [json.loads(line) for line in (self.root / 'speaker-reads').read_text().splitlines()]
        position = 0
        for start, count in requests:
            self.assertEqual(start, position)
            self.assertLessEqual(count, 16000)
            position += count
        self.assertEqual(position, max(result['meeting']['track_frames']))
        view = result['conversation']['segments']
        self.assertEqual({s.get('speaker') for s in view}, {'Speaker 1', 'Speaker 2'})
        for source, label in [('microphone.pcm', 'Microphone'), ('system.pcm', 'System')]:
            audio = (directory / source).read_bytes()
            expected = {hashlib.sha256(audio[:64000]).hexdigest(), hashlib.sha256(audio[64000:]).hexdigest()}
            self.assertTrue(expected.issubset({s['text'] for s in view}), (source, expected, view))
            raw = [s for s in result['segments'] if s['speaker'] == label]
            self.assertEqual(len(raw), 2)
            self.assertEqual({s['text'] for s in raw}, expected, 'channel and speaker views must share the same recognized evidence')
        self.assertEqual(result['speaker_diarization']['detected_speaker_count'], 2)

    def test_worker_failure_does_not_interrupt_transcription_or_capture(self):
        self.env['SPEAKER_FAIL'] = '1'
        process = self.meeting.spawn('--duration', 3)
        events = self.meeting.through(process, 'completed')
        self.assertEqual(process.wait(timeout=5), 0, process.stderr.read().decode())
        self.assertTrue(any(e['type'] == 'speaker_status' and e['data']['state'] == 'unavailable' for e in events))
        result = events[-1]['data']['result']
        self.assertTrue(all(s.get('speaker') is None for s in result['conversation']['segments']))
        self.assertTrue(all(count >= 3 * 16000 for count in result['meeting']['track_frames']))

    def test_reading_view_uses_the_same_pathological_repeat_cleanup_as_normal_transcription(self):
        model = self.root / 'worker'
        source = model.read_text()
        original = 'text = hashlib.sha256(audio.readframes(audio.getnframes())).hexdigest()'
        self.assertIn(original, source)
        model.write_text(source.replace(original, 'text = "yes " * 8 + "done."'))
        process = self.meeting.spawn('--duration', 3)
        events = self.meeting.through(process, 'completed')
        self.assertEqual(process.wait(timeout=5), 0)
        result = events[-1]['data']['result']
        self.assertNotIn('yes yes yes', result['text'])
        self.assertNotIn('yes yes yes', result['conversation']['text'])

    def test_saved_tracks_with_different_lengths_keep_speakers_on_surviving_audio(self):
        process = self.meeting.spawn('--duration', 3)
        events = self.meeting.through(process, 'completed')
        self.assertEqual(process.wait(timeout=5), 0)
        directory = Path(events[-1]['data']['directory'])
        manifest_path = directory / 'meeting.json'
        manifest = json.loads(manifest_path.read_text())
        audio = [(directory / name).read_bytes() for name in ('microphone.pcm', 'system.pcm')]
        for short, retained_frames in ((0, 16000), (1, 16000), (0, 0), (1, 0)):
            changed = json.loads(json.dumps(manifest))
            changed['track_frames'][short] = retained_frames
            manifest_path.write_text(json.dumps(changed))
            for index, name in enumerate(('microphone.pcm', 'system.pcm')):
                (directory / name).write_bytes(audio[index][:retained_frames * 2] if index == short else audio[index])
            replay = subprocess.run([str(meeting_tests.fixture.BINARY), 'meeting', 'transcribe', str(directory),
                                     '--model', 'ultra', '--json'], env=self.env, cwd=self.root,
                                    capture_output=True, text=True, timeout=20)
            self.assertEqual(replay.returncode, 0, replay.stderr)
            replay_events = [json.loads(line) for line in replay.stdout.splitlines()]
            self.assertFalse(any(e['type'] == 'speaker_status' for e in replay_events), replay.stderr)
            result = replay_events[-1]['data']['result']
            self.assertEqual(result['speaker_diarization']['detected_speaker_count'], 2)
            self.assertEqual({s.get('speaker') for s in result['conversation']['segments']}, {'Speaker 1', 'Speaker 2'})

    def replay_saved_audio(self, **environment):
        process = self.meeting.spawn('--duration', 3)
        events = self.meeting.through(process, 'completed')
        self.assertEqual(process.wait(timeout=5), 0)
        directory = Path(events[-1]['data']['directory'])
        manifest_path = directory / 'meeting.json'
        manifest = json.loads(manifest_path.read_text())
        manifest['track_frames'] = [150 * 16000, 130 * 16000 + 123]
        manifest_path.write_text(json.dumps(manifest))
        for name, frames in zip(('microphone.pcm', 'system.pcm'), manifest['track_frames']):
            (directory / name).write_bytes(b'\x01\x02' * frames)
        self.env.update(SYSTEM_ONLY='1', SPEAKER_CONFIRM='1', FSCRIPT_BUFFER_MEETINGS='1', **environment)
        replay = subprocess.run([str(meeting_tests.fixture.BINARY), 'meeting', 'transcribe', str(directory),
                                 '--model', 'ultra', '--json'], env=self.env, cwd=self.root,
                                capture_output=True, text=True, timeout=30)
        self.assertEqual(replay.returncode, 0, replay.stderr)
        return manifest, [json.loads(line) for line in replay.stdout.splitlines()]

    def test_saved_microphone_is_recognized_while_speaker_detection_is_still_running(self):
        manifest, replay_events = self.replay_saved_audio(SPEAKER_DELAY='0.05')
        updates = [e['data']['timeline_changes']['upsert'] for e in replay_events if e['type'] == 'update']
        first_system = next(i for i, u in enumerate(updates) if any(r['source_id'] == 'system' for r in u))
        early = [r for u in updates[:first_system] for r in u]
        # Local speech does not wait for detection. Remote speech does, because
        # its boundaries may still change, and is then published in steps.
        self.assertGreaterEqual(max((r['core_end_frame'] for r in early), default=0), 48 * 16000)
        self.assertGreater(sum(any(r['source_id'] == 'system' for r in u) for u in updates), 2)
        timeline = replay_events[-1]['data']['result']['timeline']
        self.assertEqual(timeline['source_frames'],
                         dict(zip(('microphone', 'system'), manifest['track_frames'])))

    def test_speakers_survive_detection_ending_during_recognition(self):
        # The helper answers everything and exits while the caller is still busy.
        _, replay_events = self.replay_saved_audio(MEETING_INFERENCE_DELAY='0.1')
        self.assertNotIn('Speaker labels unavailable', json.dumps(replay_events))
        self.assertIn('speaker_diarization', replay_events[-1]['data']['result'])

    @unittest.skipUnless(sys.platform == 'darwin', 'Default native-worker discovery is macOS-specific')
    def test_a_public_fscript_symlink_finds_the_private_worker_beside_its_actual_binary(self):
        payload = self.root / 'CLI payload'
        payload.mkdir()
        shutil.copy2(meeting_tests.fixture.BINARY, payload / 'fscript')
        shutil.copy2(self.root / 'speaker worker', payload / 'FastTranscriptSpeakers')
        entry = self.root / 'fscript'
        entry.symlink_to(payload / 'fscript')
        self.env.pop('FSCRIPT_MEETING_SPEAKERS_BINARY')
        arguments = self.meeting.command('--duration', 3)
        arguments[0] = str(entry)
        process = subprocess.Popen(arguments, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, env=self.env, cwd=self.root, bufsize=0)
        self.addCleanup(self.meeting.stop, process)
        events = self.meeting.through(process, 'completed')
        self.assertEqual(process.wait(timeout=5), 0, process.stderr.read().decode())
        self.assertEqual(events[-1]['data']['result']['speaker_diarization']['detected_speaker_count'], 2)

    def test_cancellation_terminates_a_worker_with_blocked_stdin(self):
        self.env['SPEAKER_HANG'] = '1'
        process = self.meeting.spawn('--control')
        self.meeting.through(process, 'ready')
        process.stdin.write(b'{"action":"start"}\n'); process.stdin.flush()
        self.meeting.through(process, 'update')
        began = time.monotonic()
        process.stdin.write(b'{"action":"cancel"}\n'); process.stdin.flush()
        self.meeting.through(process, 'cancelled')
        self.assertEqual(process.wait(timeout=5), 0)
        self.assertLess(time.monotonic() - began, 3)
        pid = (self.root / 'speaker-pids').read_text().strip()
        state = subprocess.run(['ps', '-p', pid, '-o', 'stat='], text=True, capture_output=True)
        self.assertTrue(state.returncode != 0 or state.stdout.strip().startswith('Z'), state.stdout)


if __name__ == '__main__':
    unittest.main()
