"""Completed-document export E2E and differential checks against batch renderers."""
import json
import os
from pathlib import Path
import subprocess
import unittest

from tests import test_media_range_cli as media_fixture

CONTROL = Path(os.environ.get('FSCRIPT_TEST_BINARY', Path(__file__).resolve().parents[1] / 'target/release/fscript')).resolve()


class TranscriptExportCLI(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        media_fixture.MediaRangeCLI.setUpClass()

    def setUp(self):
        self.fixture = media_fixture.MediaRangeCLI()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.root = self.fixture.root
        self.document = self.fixture.run_cli(self.fixture.source)
        self.source = self.root / 'meeting.json'
        self.source.write_text(json.dumps(self.document), encoding='utf-8')

    def export(self, *args, input=None, success=True):
        # Export must not need the media tools or model worker.
        env = dict(self.fixture.env, FSCRIPT_PYTHON_BINARY='/missing/model-worker', PATH='/missing/media-tools')
        result = subprocess.run([str(CONTROL), '--quiet', 'export', *map(str, args)],
                                cwd=self.root, env=env, input=input, capture_output=True, timeout=10)
        self.assertEqual(result.returncode == 0, success, result.stderr.decode())
        return result

    def test_library_review_and_split(self):
        directory = self.root / "meetings" / "session"
        directory.mkdir(parents=True)
        path = directory / "transcript.json"
        (directory / "meeting.json").write_text(json.dumps({"state":"stopped","started_at_unix_ms":1000}))
        (directory / "notes.md").write_text("Backlog")
        (directory / "microphone.pcm").write_bytes(b"1234")
        self.document.update(segments=[
            dict(start_s=t, end_s=t+1, text=word, speaker="A")
            for t,word in [(5,"Hello"),(6,"Breno"),(320,"Another call")]])
        original = json.dumps(self.document)
        path.write_text(original)

        def run(*args, data=None):
            result = subprocess.run([str(CONTROL), "--json", *map(str,args)], input=data,
                                    capture_output=True, cwd=self.root, env=self.fixture.env, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(result.stdout)

        listing = run("library", "--root", self.root, "--latest")
        self.assertEqual(listing["items"][0]["audio_bytes"], 4)
        self.assertTrue(run("library", "--root", self.root, "backlog")["items"][0]["notes"])
        self.assertEqual(len(run("library", "--root", self.root, "--older-than-days", "90")["items"]), 1)
        self.assertEqual(run("library", "--root", self.root, "--older-than-days", "400000")["items"], [])
        self.assertEqual(run("review",path)["suggested_splits"], [3])
        copy = Path(run("review",path,"--cue","2","--text-file","-","--speaker","Ana","--all",
                        "--paragraph",data="Olá".encode())["documents"][0])
        read = json.loads(self.export(copy,"--format","json","--stdout").stdout)
        self.assertEqual(read["text"], "Hello\n\nOlá\n\nAnother call")
        self.assertEqual([s["speaker"] for s in read["segments"]], ["Ana"] * 3)
        self.assertEqual(run("library","--root",self.root,"OLÁ")["items"][0]["seconds"],6)
        self.assertEqual(len(run("library","--root",self.root,"breno")["items"]),0)
        revision = run("review", copy)["revision"]
        run("review",copy,"--cue","1","--speaker","Ben", "--expect", revision)
        stale = subprocess.run([str(CONTROL), "review", str(copy), "--cue", "1", "--speaker", "Wrong",
                                "--expect", revision], env=self.fixture.env, capture_output=True, timeout=5)
        self.assertNotEqual(stale.returncode, 0)
        self.assertEqual(run("review", copy)["segments"][0]["speaker"], "Ben")
        parts = run("review",copy,"--cue","3","--split")["documents"]
        self.assertEqual(len(parts),2)
        self.assertEqual(json.loads(Path(parts[1]).read_text())["text"],"Another call")
        self.assertEqual(len(run("library","--root",self.root)["items"]),3)
        self.assertEqual(path.read_text(),original)
        link = self.root / "link"
        link.symlink_to(directory)
        self.assertEqual(len(run("library","--root",self.root,"Olá")["items"]),2)
        self.export(copy, "--format", "vtt", "--stdout")
        self.assertEqual(json.loads(Path(parts[0]).read_text())["paragraph_breaks"], [1])
        run("review", parts[0], "--cue", "2", "--split")
        self.assertEqual(len(run("library", "--root", self.root)["items"]), 5)

    def test_all_export_formats_match_batch_without_loading_a_model(self):
        formats = {'text': '--text', 'plain': '--text=plain', 'compact': '--text=compact',
                   'speakers': '--speakers', 'srt': '--srt', 'vtt': '--vtt'}
        for name, flag in formats.items():
            with self.subTest(format=name):
                batch = subprocess.run([str(media_fixture.BINARY), str(self.fixture.source),
                                        '--model', 'ultra', '--quiet', '--no-diarization', flag, '--stdout'],
                                       env=self.fixture.env, cwd=self.root, text=True, capture_output=True, check=True)
                exported = self.export(self.source, '--format', name, '--stdout')
                self.assertEqual(exported.stdout.decode(), batch.stdout)
        document = self.export(self.source, '--format', 'json', '--stdout')
        self.assertEqual(json.loads(document.stdout), self.document)
        default = self.export(self.source)
        target = self.root / 'meeting.transcript.txt'
        self.assertEqual(default.stdout.decode().strip(), str(target.resolve()))
        self.assertEqual(target.read_text().strip(), self.export(self.source, '--stdout').stdout.decode().strip())
        conventional = self.root / 'lecture.transcript.json'
        conventional.write_bytes(self.source.read_bytes())
        saved = self.export(conventional)
        self.assertEqual(saved.stdout.decode().strip(), str((self.root / 'lecture.transcript.txt').resolve()))

    def test_legacy_meeting_exports_share_one_conversation_and_keep_raw_json(self):
        speech = 'The complete proposal will be ready by Friday.'
        channels = [dict(start_s=0, end_s=4, text=speech, speaker=source) for source in ['Microphone', 'System']]
        self.document.update(transcript_source='local-meeting-channels', text='\n'.join(s['speaker'] + ': ' + speech for s in channels), segments=channels)
        self.source.write_text(json.dumps(self.document))
        original = self.source.read_bytes()
        for format in ['text', 'plain', 'compact', 'speakers', 'srt', 'vtt']:
            output = self.export(self.source, '--format', format, '--stdout').stdout.decode()
            # Subtitle cues wrap long lines, so compare the cue text with line breaks undone.
            readable = output.replace('\n', ' ') if format in ('srt', 'vtt') else output
            self.assertEqual(readable.count(speech), 1, format)
            self.assertNotIn('Microphone:', output)
            self.assertNotIn('System:', output)
        document = json.loads(self.export(self.source, '--format', 'json', '--stdout').stdout)
        self.assertEqual(document['segments'], channels)
        self.assertEqual(document['conversation']['text'], speech)
        self.assertEqual(self.source.read_bytes(), original)

    def test_meeting_prose_groups_chunks_but_keeps_subtitle_cues_and_all_words(self):
        segments = [dict(start_s=start, end_s=end, text=text, speaker='System') for start,end,text in
                    [(0,1,'The first sentence.'),(1.1,2,'The next sentence.'),(5,6,'After a pause.')]]
        self.document.update(transcript_source='local-meeting-channels', segments=segments, text='raw')
        self.source.write_text(json.dumps(self.document))
        expected = 'The first sentence. The next sentence.\n\nAfter a pause.'
        plain = self.export(self.source,'--format','plain','--stdout').stdout.decode().strip()
        self.assertEqual(plain, expected)
        doc = json.loads(self.export(self.source,'--format','json','--stdout').stdout)
        self.assertEqual(doc['conversation']['text'], plain)
        self.assertEqual(len(doc['conversation']['paragraphs']), 2)
        self.assertEqual(len(doc['conversation']['segments']), 3)
        self.assertEqual(doc['segments'], segments)
        srt = self.export(self.source,'--format','srt','--stdout').stdout.decode()
        self.assertEqual(srt.count(' --> '),3)
        self.assertEqual([p['text'] for p in doc['conversation']['paragraphs']], plain.split('\n\n'))

    def test_document_completed_event_and_jsonl_stdin_produce_identical_exports(self):
        events = [dict(version=1, job_id='j', sequence=i, type=kind, data=data)
                  for i, (kind, data) in enumerate([('started', {}), ('update', {'text': 'partial'}),
                                                   ('completed', {'result': self.document})])]
        stream = '\n'.join(map(json.dumps, events))
        for name in ['text', 'plain', 'compact', 'speakers', 'srt', 'vtt', 'json']:
            expected = self.export(self.source, '--format', name, '--stdout').stdout
            for content in [json.dumps(self.document), json.dumps(events[-1]), stream]:
                with self.subTest(format=name, content=content[:40]):
                    actual = self.export('-', '--format', name, input=content.encode()).stdout
                    self.assertEqual(actual, expected)
        target = self.root / 'subtitle.srt'
        result = self.export(self.source, target, '--format', 'srt', '--json')
        metadata = json.loads(result.stdout)
        self.assertEqual(metadata['version'], 1)
        self.assertEqual(metadata['output_path'], str(target.resolve()))
        self.assertEqual(metadata['content'] + '\n', target.read_text())

    def test_invalid_incomplete_and_source_replacement_leave_existing_files_intact(self):
        target = self.root / 'keep.txt'
        target.write_text('previous')
        for value in ['', '{broken', '{"text":"not a full result"}',
                      '{"version":1,"job_id":"j","sequence":0,"type":"started","data":{}}\n']:
            self.export('-', target, input=value.encode(), success=False)
            self.assertEqual(target.read_text(), 'previous')
        before = self.source.read_bytes()
        self.export(self.source, self.source, '--format', 'json', success=False)
        self.assertEqual(self.source.read_bytes(), before)
        link = self.root / 'source-link.json'
        link.symlink_to(self.source)
        self.export(self.source, link, success=False)
        self.assertEqual(self.source.read_bytes(), before)

    def test_clipboard_delivery_matches_renderer_and_never_creates_an_export_file(self):
        import sys
        program = self.root / 'clipboard'
        capture = self.root / 'clipboard-content'
        program.write_text('#!' + sys.executable + "\nimport os, pathlib, sys\nif os.environ.get('COPY_FAIL'): print('clipboard unavailable', file=sys.stderr); sys.exit(7)\npathlib.Path(os.environ['COPY_CAPTURE']).write_bytes(sys.stdin.buffer.read())\n")
        program.chmod(0o755)
        self.fixture.env.update(FSCRIPT_CLIPBOARD_BINARY=str(program), COPY_CAPTURE=str(capture))
        for format in ['plain', 'compact', 'srt', 'vtt', 'json']:
            expected = self.export(self.source, '--format', format, '--stdout').stdout[:-1]
            actual = self.export(self.source, '--format', format, '--copy', '--json')
            metadata = json.loads(actual.stdout)
            self.assertIsNone(metadata['output_path'])
            self.assertEqual(capture.read_bytes(), expected)
            self.assertEqual(metadata['content'].encode(), expected)
        self.assertFalse((self.root / 'meeting.transcript.txt').exists())
        for args in [('--paste',), ('--target-pid', '1'), ('--paste', '--target-pid', '0'),
                     ('--copy', '--output', self.root / 'not-created.txt')]:
            self.export(self.source, *args, success=False)
        self.fixture.env['COPY_FAIL'] = '1'
        result = self.export(self.source, '--copy', success=False)
        self.assertIn(b'clipboard unavailable', result.stderr)
        self.assertEqual(json.loads(self.source.read_text()), self.document)

    def test_explicit_markdown_export_preserves_notes_without_calling_an_agent(self):
        source = self.root / 'notes.md'
        text = '# Summary\n\nDecisions: ship Friday. 🦀\n\n'
        source.write_text(text, encoding='utf-8')
        result = self.export(source, '--format', 'markdown')
        saved = Path(result.stdout.decode().strip())
        self.assertEqual(saved, (self.root / 'notes.export.md').resolve())
        self.assertEqual(saved.read_text(), text)
        self.assertEqual(self.export(source, '--format', 'markdown', '--stdout').stdout.decode(), text)
        self.export(source, source, '--format', 'markdown', success=False)
        self.assertEqual(source.read_text(), text)


if __name__ == '__main__':
    unittest.main()
