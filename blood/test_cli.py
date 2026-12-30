"""Black-box regression tests. Point FSCRIPT_MODEL_DIR at an installed bundle."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import wave

ROOT = Path(__file__).resolve().parent
CLI = ROOT / "build" / "fscript"
REPO = Path(os.environ.get("FSCRIPT_REPO", ROOT.parent))
CLIP = REPO / "tests/fixtures/jfk.wav"


def run(*args, data=None, ok=True):
    p = subprocess.run([CLI, *args], env=dict(os.environ, FSCRIPT_CONFIG_FILE=str(ROOT / "build/unused-test-settings.json")), input=data, capture_output=True, timeout=90)
    if (p.returncode == 0) != ok:
        raise AssertionError((p.returncode, p.stdout, p.stderr))
    return p.stdout.decode()


class Transcription(unittest.TestCase):
    def test_errors(self):
        for flags in (["--end", "0"], ["--chunk", "3", "--overlap", "3"],
                      ["--unknown"], ["--srt", "--json"], ["--last", "5", "--start", "0"], ["--start", "4", "--end", "3"],
                      ["--start", "nan"], ["--last", "-1"]):
            self.assertFalse(run(CLIP, *flags, ok=False))

    def test_lane_options(self):
        for flags in (["--lanes", "0"], ["--lanes", "9"], ["--lanes", "-1"],
                      ["--lanes", "2", "--chunk", "30"], ["--lanes", "2", "--overlap", "0"],
                      ["--lanes", "2", "--stream"], ["--lanes", "2", "--model", "redux"],
                      ["--lanes", "8", "--model", "ultra", "--device", "cpu"],
                      ["--model", "whisper-base.en", "--stream"],
                      ["--model", "whisper-base.en", "--device", "cpu"]):
            self.assertFalse(run(CLIP, *flags, ok=False))

    def test_lanes(self):
        # Different lengths, silence, and repeated speech exercise compaction
        # and ensure no words are removed at a non-overlapping boundary.
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "lanes.wav"
            with wave.open(str(CLIP)) as w:
                speech = w.readframes(w.getnframes())
            with wave.open(str(path), "wb") as w:
                w.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                w.writeframes(bytes(32000) + speech + bytes(15*32000) + speech)
            def transcribe(n):
                return json.loads(run(path, "--model", "onnx", "--start", "1",
                                      "--lanes", str(n), "--json", "--stdout"))
            serial, packed = transcribe(1), transcribe(8)
            self.assertEqual([c["end_s"] for c in serial["chunks"]], [26, 38])
            self.assertEqual(packed["chunk_count"], 1)
            batch = packed["chunks"][0]["batch"]
            self.assertEqual(batch["lane_ends_s"], [26, 38])
            self.assertLess(batch["joint_calls"], sum(c["batch"]["joint_calls"] for c in serial["chunks"]))
            for d in (serial, packed):
                self.assertEqual(d["audio_seconds"], 37)
                self.assertEqual(d["text"].lower().count("fellow americans"), 2)
                self.assertEqual(d["text"], " ".join(s["text"] for s in d["segments"]))
                self.assertTrue(all(1 <= s["start_s"] <= s["end_s"] <= 38 for s in d["segments"]))
                self.assertTrue(any(s["start_s"] >= 26 for s in d["segments"]))
            saved = run("export", "-", "--format", "json", data=json.dumps(packed).encode())
            self.assertEqual(json.loads(saved), packed)

    @unittest.skipUnless(os.environ.get("FSCRIPT_TEST_METAL_MODELS"), "optional Metal weights")
    def test_metal(self):
        doc = json.loads(run(CLIP, "--model", "whisper-base.en", "--model-dir",
                             os.environ["FSCRIPT_TEST_METAL_MODELS"], "--json", "--stdout"))
        self.assertEqual(doc["model"]["device"], "metal")
        batch = doc["chunks"][0]["batch"]
        self.assertEqual(batch["lane_ends_s"], [11])
        self.assertGreater(batch["encoder_seconds"], 0)
        self.assertGreater(batch["decoder_seconds"], 0)
        self.assertLessEqual(batch["encoder_seconds"] + batch["decoder_seconds"],
                             doc["chunks"][0]["transcribe_seconds"])
        self.assertIn("my fellow americans", doc["text"].lower())
        self.assertEqual(doc["text"], " ".join(s["text"] for s in doc["segments"]))

    def test_models(self):
        with tempfile.TemporaryDirectory() as directory:
            env = dict(os.environ, FSCRIPT_CONFIG_FILE=str(Path(directory) / "settings.json"))
            def models(*args):
                raw = subprocess.check_output([CLI,"models",*args,"--json"], env=env)
                return json.loads(raw)
            self.assertEqual(models()["effective_model"], "parakeet-v3-int8")
            self.assertEqual(models("set","ultra")["saved_default"], "parakeet-ultra")
            self.assertEqual(models("get")["effective_model"], "parakeet-ultra")
            self.assertIsNone(models("reset")["saved_default"])

    def test_file_catalog(self):
        with tempfile.TemporaryDirectory() as folder:
            config = Path(folder) / "default.json"
            env = dict(os.environ, FSCRIPT_CONFIG_FILE=str(config), FSCRIPT_MODELS_HOME=folder)
            env.pop("FSCRIPT_MODEL_DIR", None)
            def invoke(*args, ok=True):
                p = subprocess.run([CLI, *args], env=env, text=True, capture_output=True, timeout=30)
                self.assertEqual(p.returncode == 0, ok, p.stderr)
                return p.stdout if ok else p.stderr
            def catalog():
                return {m["name"]: m for m in json.loads(invoke("models", "--json"))["models"]}
            invoke("models", "set", "ultra")
            before = config.read_bytes()
            items = catalog()
            self.assertEqual({m["language"] for m in items.values() if m["runtime"] == "tinyasr"},
                             {"pt", "en", "es", "it"})
            self.assertTrue(items["whisper-base.en"]["batch_only"])
            self.assertFalse(items["tinyasr-pt"]["batch_only"])
            self.assertFalse((Path(folder) / "tinyasr").exists())
            invoke("models", "set", "tinyasr-pt", ok=False)
            invoke("models", "install", "../invalid", ok=False)
            invoke(CLIP, "--model", "tinyasr-pt", "--device", "mps", ok=False)
            self.assertEqual(config.read_bytes(), before)
            if items["tinyasr-pt"]["availability"] == "download":
                pack = Path(folder) / "tinyasr"
                pack.mkdir()
                (pack / "en-es-it-pt.tzf").touch()
                self.assertEqual(catalog()["tinyasr-pt"]["availability"], "download")
                (pack / "silero_vad.onnx").touch()
                invoke("models", "set", "tinyasr-pt")
                self.assertEqual(json.loads(config.read_text()),
                                 {"model": "parakeet-ultra", "file_model": "tinyasr-pt"})
                self.assertEqual(catalog()["tinyasr-it"]["availability"], "installed")
                self.assertEqual(invoke("models", "get").strip(), "tinyasr-pt")
                invoke("models", "set", "onnx")
                self.assertNotIn("file_model", json.loads(config.read_text()))
            config.write_text(json.dumps({"model": "parakeet-ultra", "file_model": "whisper-base.en"}))
            for flags in (["--stream"], ["--chunk", "30"], ["--overlap", "1"]):
                self.assertIn("batch", invoke(CLIP, *flags, ok=False))

    @unittest.skipUnless(os.environ.get("FSCRIPT_TEST_TINYASR"), "optional TinyASR weights")
    def test_tinyasr(self):
        args = [CLIP, "--model", "tinyasr-en", "--model-dir", os.environ["FSCRIPT_TEST_TINYASR"], "--json"]
        doc = json.loads(run(*args, "--stdout"))
        self.assertEqual(doc["model"]["runtime"], "tinyasr")
        self.assertIn("fellow americans", doc["text"].lower())
        self.assertTrue(all(0 <= s["start_s"] <= s["end_s"] <= 11 for s in doc["segments"]))
        events = [json.loads(line) for line in run(*args, "--stream").splitlines()]
        self.assertEqual(events[-1]["type"], "completed")
        self.assertIn("country", events[-1]["data"]["result"]["text"].lower())

    def test_stream_failure(self):
        out = run("/does/not/exist.wav", "--stream", "--json", ok=False)
        events = [json.loads(line) for line in out.splitlines()]
        self.assertEqual([e["type"] for e in events], ["started","error"])
        self.assertEqual(events[-1]["sequence"],1)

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
        raw = run(CLIP, "--stream", "--json", "-D")
        events = [json.loads(line) for line in raw.splitlines()]
        self.assertEqual([e["sequence"] for e in events], list(range(len(events))))
        self.assertEqual(events[0]["type"], "started")
        self.assertEqual(events[1]["type"], "ready")
        self.assertEqual(events[-1]["type"], "completed")
        doc = events[-1]["data"]["result"]
        self.assertGreater(doc["chunk_count"], 1)
        self.assertIn("fellow americans", doc["text"].lower())
        self.assertTrue(doc["text"].lower().endswith("for your country."))
        self.assertEqual(events[-2]["data"]["text"], doc["text"])
        self.assertTrue(all(doc["text"].startswith(e["data"]["text"])
                            for e in events[2:-1]))
        self.assertAlmostEqual(doc["audio_seconds"], 11.0)
        self.assertEqual(json.loads(run("export", "-", "--format", "json",
                                        data=raw.encode())), doc)
        run("export", "-", data=raw.splitlines()[0].encode(), ok=False)

    def test_ultra_read_ahead(self):
        # A bounded handshake checks that the parent drains FFmpeg while
        # waiting for both the initial hello and the next GPU completion.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            ffmpeg = root / "ffmpeg"
            worker = root / "worker"
            ffmpeg.write_text("""#!/usr/bin/env python3
from pathlib import Path
import sys
sys.stdout.buffer.write(bytes(30 * 32000))
sys.stdout.buffer.flush()
Path(__file__).with_name("first").touch()
sys.stdout.buffer.write(bytes(20 * 32000))
sys.stdout.buffer.flush()
Path(__file__).with_name("second").touch()
""")
            worker.write_text("""#!/usr/bin/env python3
from pathlib import Path
import json, os, sys, time, wave
def wait(name):
    limit = time.monotonic() + 5
    while not Path(__file__).with_name(name).exists():
        assert time.monotonic() < limit
        time.sleep(0.01)
wait("first")
if os.getenv("BAD_HELLO"):
    print(json.dumps({"error":"startup failed"}), flush=True)
    sys.exit(1)
print(json.dumps(dict(ready=True, device="metal", model_dir="test", load_seconds=0.1)), flush=True)
for i, line in enumerate(sys.stdin):
    request = json.loads(line)
    wait("second")
    with wave.open(request["audio_path"]) as f:
        assert f.getnframes() == 400000
    words = [[dict(start_s=0.1, end_s=0.2, text=f"batch{i}")]]
    print(json.dumps(dict(words=words, lane_steps=[1], joint_calls=16,
                          encoder_seconds=0.1, decoder_seconds=0.1)), flush=True)
""")
            for exe in (ffmpeg, worker):
                exe.chmod(0o700)
            env = dict(os.environ, PATH=directory + os.pathsep + os.environ["PATH"],
                       FSCRIPT_PYTHON_BINARY=str(worker))
            args = [CLI, CLIP, "--model", "ultra", "--lanes", "1", "--json", "--stdout", "-D"]
            doc = json.loads(subprocess.check_output(args, env=env, timeout=20))
            self.assertEqual(doc["text"], "batch0 batch1")
            self.assertEqual(doc["audio_seconds"], 50)
            self.assertEqual(doc["load_seconds"], 0.1)
            failed = subprocess.run(args, env=dict(env, BAD_HELLO="1"), capture_output=True, timeout=20)
            self.assertNotEqual(failed.returncode, 0)
            self.assertIn(b"startup failed", failed.stderr)
            self.assertFalse(failed.stdout)

    def test_ultra_batch_protocol(self):
        with tempfile.TemporaryDirectory() as directory:
            audio = Path(directory) / "silence.wav"
            with wave.open(str(audio), "wb") as f:
                f.setparams((1, 2, 16000, 0, "NONE", ""))
                f.writeframes(bytes(32000 * 208 + 2))
            worker = Path(directory) / "python"
            worker.write_text("""#!/usr/bin/env python3
import json, os, sys, wave
assert sys.argv[2].endswith("ultra_lanes.py") and sys.argv[-1] == "8"
print(json.dumps(dict(ready=True, device="metal", model_dir="test", load_seconds=0.1)), flush=True)
for i, line in enumerate(sys.stdin):
    request = json.loads(line)
    cuts = request["cuts"]
    assert cuts == ([k*400000 for k in range(9)] if i == 0 else [0, 112001])
    with wave.open(request["audio_path"]) as f:
        assert f.getnframes() == cuts[-1]
    n = len(cuts)-1
    words = [[dict(start_s=0.1,end_s=0.2,text=f"part{i}.{j}")] for j in range(n)]
    if i and os.getenv("TRUNCATE_BATCH"):
        words = []
    print(json.dumps(dict(words=words, lane_steps=[12]*n, joint_calls=16,
                          encoder_seconds=0.5, decoder_seconds=0.1)), flush=True)
""")
            worker.chmod(0o700)
            env = dict(os.environ, FSCRIPT_PYTHON_BINARY=str(worker))
            cmd = [CLI, audio, "--start", "1", "--model", "ultra", "--lanes", "8",
                   "--json", "--stdout", "-D"]
            doc = json.loads(subprocess.check_output(cmd, env=env, timeout=30))
            self.assertEqual(doc["model"]["runtime"], "ultra-metal")
            self.assertEqual(doc["text"].split(), [f"part0.{k}" for k in range(8)]+["part1.0"])
            self.assertEqual(doc["chunks"][0]["batch"]["lane_steps"], [12]*8)
            self.assertAlmostEqual(doc["chunks"][-1]["end_s"], 208+1/16000)
            self.assertAlmostEqual(doc["segments"][-1]["start_s"], 201.1)
            self.assertEqual(json.loads(run("export", "-", "--format", "json",
                                            data=json.dumps(doc).encode())), doc)
            failed = subprocess.run(cmd, env=dict(env, TRUNCATE_BATCH="1"), capture_output=True, timeout=30)
            self.assertNotEqual(failed.returncode, 0)
            self.assertIn(b"incomplete Ultra batch", failed.stderr)
            self.assertFalse(failed.stdout)

    @unittest.skipUnless(os.environ.get("FSCRIPT_TEST_ULTRA"), "optional Ultra weights")
    def test_ultra_metal(self):
        with tempfile.TemporaryDirectory() as directory:
            audio = Path(directory) / "lanes.wav"
            with wave.open(str(CLIP)) as w:
                speech = w.readframes(w.getnframes())
            with wave.open(str(audio), "wb") as w:
                w.setparams((1, 2, 16000, 0, "NONE", ""))
                w.writeframes((speech + bytes(14*32000))*7 + speech)
            def transcribe(n):
                return json.loads(run(audio, "--model", "ultra", "--lanes", str(n),
                                      "--model-dir", os.environ["FSCRIPT_TEST_ULTRA"], "-D", "--json", "--stdout"))
            packed, serial = transcribe(8), transcribe(1)
            self.assertEqual(packed["text"], serial["text"])
            self.assertEqual(packed["text"].lower().count("fellow americans"), 8)
            # Fast math in the recurrent gates once caused long runs of
            # the same word, even on lanes that started correctly.
            tokens = packed["text"].lower().split()
            self.assertFalse(any(len(set(tokens[i:i+5])) == 1 for i in range(len(tokens)-4)))
            batch = packed["chunks"][0]["batch"]
            self.assertEqual(batch["lane_steps"], [c["batch"]["lane_steps"][0] for c in serial["chunks"]])
            self.assertGreater(min(batch["lane_steps"]), 0)
            self.assertEqual(batch["joint_calls"], 16*((max(batch["lane_steps"])+15)//16))
            self.assertLess(batch["joint_calls"], sum(batch["lane_steps"]))

    def test_worker_reuse(self):
        with tempfile.TemporaryDirectory() as directory:
            worker = Path(directory) / "python"
            worker.write_text("""#!/usr/bin/env python3
import json, sys, wave
print(json.dumps(dict(ready=True, load_seconds=0.1, device="cpu", model_dir="test")), flush=True)
for n, line in enumerate(sys.stdin, 1):
    with wave.open(json.loads(line)["audio_path"]) as wav:
        assert (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) == (16000, 1, 2)
    span = dict(start=1.4, end=1.8, text=f"chunk{n}")
    print(json.dumps(dict(text=span["text"], segments=[span])), flush=True)
""")
            worker.chmod(0o700)
            env = dict(os.environ, FSCRIPT_PYTHON_BINARY=str(worker))
            raw = subprocess.check_output([CLI, CLIP, "--stream", "--model", "ultra",
                                           "--json", "-D"], env=env, timeout=30)
            doc = json.loads(raw.splitlines()[-1])["data"]["result"]
            self.assertEqual(doc["model"]["runtime"], "photon")
            self.assertEqual(doc["text"], "chunk1 chunk2")


if __name__ == "__main__":
    unittest.main()
