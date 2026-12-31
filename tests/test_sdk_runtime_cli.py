"""Test SDK provisioning and offline reuse through the CLI without real downloads."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import wave

ROOT = Path(__file__).resolve().parents[1]
BINARY = Path(os.environ.get("FSCRIPT_TEST_BINARY", ROOT / "target/release/fscript"))
WORKER = '''import json, sys
print(json.dumps(dict(ready=True, device="cpu", model_dir="fixture", load_seconds=0.1)), flush=True)
for line in sys.stdin:
    json.loads(line)
    print(json.dumps(dict(text="Runtime works.", segments=[dict(start=0, end=1, text="Runtime works.")])), flush=True)
'''


class SdkRuntimeCliTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.env = {key: value for key, value in os.environ.items()
                    if not key.startswith(("FSCRIPT_", "UV_"))}
        self.env.update(PATH=str(self.root), FSCRIPT_RUNTIME_DIR=str(self.root / "runtimes"),
                        FSCRIPT_CONFIG_FILE=str(self.root / "config.json"))
        self.audio = self.root / "audio.wav"
        with wave.open(str(self.audio), "wb") as audio:
            audio.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
            audio.writeframes(b"\0\0" * 16000)
        self.script("ffprobe", 'import json\nprint(json.dumps({"streams": [{"codec_type": "audio", "sample_rate": "16000", "channels": 1, "codec_name": "pcm_s16le", "bits_per_sample": 16}]}))')
        self.script("uv", f'''import os, sys
from pathlib import Path
root = Path(__file__).parent
with (root / "calls").open("a") as calls:
    calls.write(sys.argv[1] + "\\n")
assert os.environ["UV_CACHE_DIR"] == str(root / "runtimes/uv-cache")
print("installer diagnostic")
if sys.argv[1] == "venv":
    python = Path(sys.argv[-1]) / "bin/python"
    python.parent.mkdir(parents=True)
    python.write_text({('#!' + sys.executable + chr(10) + WORKER)!r})
    python.chmod(0o755)
elif os.environ.get("FAIL_INSTALL"):
    sys.exit(1)
else:
    assert "tokenizers==0.23.3" in sys.argv
''')

    def script(self, name, code):
        path = self.root / name
        path.write_text(f"#!{sys.executable}\n{code}\n")
        path.chmod(0o755)
        return path

    def run_cli(self):
        return subprocess.run([str(BINARY), str(self.audio), "--model", "ultra", "--no-diarization", "--text=plain", "--stdout"],
                              env=self.env, text=True, capture_output=True, timeout=30)

    def test_setup_diagnostics_stay_off_stdout_and_second_run_needs_no_uv(self):
        first = self.run_cli()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(first.stdout.strip(), "Runtime works.")
        self.assertIn("installer diagnostic", first.stderr)
        self.assertEqual((self.root / "calls").read_text(), "venv\npip\n")
        (self.root / "uv").unlink()
        second = self.run_cli()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(second.stdout, first.stdout)

    def test_failed_setup_is_actionable_and_retry_completes(self):
        self.env["FAIL_INSTALL"] = "1"
        result = self.run_cli()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("first-time setup requires network access", result.stderr)
        self.assertNotIn("model worker stopped", result.stderr)
        self.env.pop("FAIL_INSTALL")
        retry = self.run_cli()
        self.assertEqual(retry.returncode, 0, retry.stderr)

    def test_existing_interpreter_skips_setup_and_cache_access(self):
        self.env["FSCRIPT_PYTHON_BINARY"] = str(self.script("prepared-python", WORKER))
        self.env["FSCRIPT_RUNTIME_DIR"] = "/unwritable/runtime"
        (self.root / "uv").unlink()
        result = self.run_cli()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.root / "calls").exists())

    def test_required_missing_diarization_fails_before_sdk_setup(self):
        self.env["FSCRIPT_DIARIZATION_BINARY"] = str(self.root / "missing-helper")
        result = subprocess.run([str(BINARY), str(self.audio), "--model", "ultra", "--diarize", "coreml", "--stdout"],
                                env=self.env, text=True, capture_output=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("speaker diarization requested", result.stderr)
        self.assertFalse((self.root / "calls").exists())
        self.assertNotIn("loading model", result.stderr)


if __name__ == "__main__":
    unittest.main()
