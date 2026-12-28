"""Black-box regression tests. Point FSCRIPT_MODEL_DIR at an installed bundle."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent
CLI = ROOT / "build" / "fscript"
REPO = Path(os.environ.get("FSCRIPT_REPO", ROOT.parent))
CLIP = REPO / "tests/fixtures/jfk.wav"


def run(*args, data=None, ok=True):
    p = subprocess.run([CLI, *args], input=data, capture_output=True, timeout=90)
    if (p.returncode == 0) != ok:
        raise AssertionError((p.returncode, p.stdout, p.stderr))
    return p.stdout.decode()


class Transcription(unittest.TestCase):
    def test_errors(self):
        for flags in (["--end", "0"], ["--chunk", "3", "--overlap", "3"],
                      ["--unknown"], ["--start", "4", "--end", "3"],
                      ["--start", "nan"], ["--last", "-1"]):
            self.assertFalse(run(CLIP, *flags, ok=False))

    def test_stdin_and_ranges(self):
        data = CLIP.read_bytes()
        self.assertIn("country", run("-", "--text=compact", data=data))
        doc = json.loads(run(CLIP, "--last", "0:05", "--json", "-D", "--stdout"))
        self.assertAlmostEqual(doc["audio_seconds"], 5, places=2)
        self.assertTrue(6 <= doc["segments"][0]["start_s"] < 11)
        self.assertFalse(run("-", "--json", data=b"", ok=False))

    def test_files_and_export(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "-quote ' & ç.wav"
            path.write_bytes(CLIP.read_bytes())
            result = Path(run(path, "-D", "--json").strip())
            doc = json.loads(result.read_text())
            self.assertIn("my fellow Americans", doc["text"])
            self.assertEqual(doc["model"]["runtime"], "onnx")
            self.assertEqual(doc["chunk_count"], 1)
            self.assertEqual(doc["text"], doc["chunks"][0]["text"])
            for fmt, prefix in [("srt", "1\n00:00:00,"), ("vtt", "WEBVTT\n\n00:00:00.")]:
                text = run("export", result, "--stdout", "--format", fmt)
                self.assertTrue(text.startswith(prefix), text)
            run(path, "-D", "--output", path, ok=False)
            self.assertEqual(path.read_bytes(), CLIP.read_bytes())

    def test_stream(self):
        events = [json.loads(line) for line in
                  run(CLIP, "--stream", "--json", "-D").splitlines()]
        self.assertEqual([e["sequence"] for e in events], list(range(len(events))))
        self.assertEqual(events[0]["type"], "started")
        self.assertEqual(events[1]["type"], "ready")
        self.assertEqual(events[-1]["type"], "completed")
        doc = events[-1]["data"]["result"]
        self.assertGreater(doc["chunk_count"], 1)
        self.assertEqual(events[-2]["data"]["text"], doc["text"])
        self.assertTrue(all(doc["text"].startswith(e["data"]["text"])
                            for e in events[2:-1]))
        self.assertAlmostEqual(doc["audio_seconds"], 11.0)


if __name__ == "__main__":
    unittest.main()
