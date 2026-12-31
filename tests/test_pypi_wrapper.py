import subprocess
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock


REPO_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO_ROOT / "python"))

from fscript._cli import bundled_binary_name, main  # noqa: E402


class PyPiWrapperTests(unittest.TestCase):
    def test_private_speaker_worker_execute_mode_is_restored_without_a_second_entrypoint(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            binary = Path(tmpdir) / bundled_binary_name()
            worker = Path(tmpdir) / "FastTranscriptSpeakers"
            for path in (binary, worker):
                path.touch(); path.chmod(0o600)
            with (
                mock.patch("fscript._cli.bundled_binary_path", return_value=binary),
                mock.patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0)) as run,
                mock.patch.object(sys, "argv", ["fscript", "meeting"]),
            ):
                self.assertEqual(main(), 0)
            for path in (binary, worker):
                self.assertTrue(path.stat().st_mode & stat.S_IXUSR)
            run.assert_called_once_with([str(binary), "meeting"], check=False)

    def test_renamed_cli_stages_under_the_launcher_name_and_preserves_helper(self):
        from runpy import run_path
        stage = run_path(str(REPO_ROOT / "scripts/build_pypi_wheel.py"))["copy_stage_tree"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tool = root / "custom-build"
            tool.write_bytes(b"cli")
            worker = root / "FastTranscriptSpeakers"
            worker.write_bytes(b"worker")
            out = root / "stage"
            out.mkdir()
            stage(out, [tool, worker])
            binaries = out / "python" / "fscript" / "bin"
            self.assertEqual((binaries / bundled_binary_name()).read_bytes(), b"cli")
            self.assertEqual((binaries / worker.name).read_bytes(), b"worker")
            self.assertFalse((binaries / tool.name).exists())

    def test_bundled_binary_name(self) -> None:
        self.assertIn(bundled_binary_name(), {"fscript", "fscript.exe"})

    def test_main_executes_bundled_binary(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_binary = Path(tmpdir) / "fscript"
            fake_binary.write_text("", encoding="utf-8")

            with (
                mock.patch("fscript._cli.bundled_binary_path", return_value=fake_binary),
                mock.patch("fscript._cli.ensure_executable") as ensure_exec,
                mock.patch("subprocess.run", return_value=subprocess.CompletedProcess(["fscript"], 7)) as run,
                mock.patch.object(sys, "argv", ["fscript", "--help"]),
            ):
                rc = main()

            self.assertEqual(rc, 7)
            ensure_exec.assert_called_once_with(fake_binary)
            run.assert_called_once_with([str(fake_binary), "--help"], check=False)

    def test_main_fails_cleanly_when_binary_is_missing(self) -> None:
        missing = Path("/definitely/missing/fscript")
        with (
            mock.patch("fscript._cli.bundled_binary_path", return_value=missing),
            mock.patch.object(sys, "argv", ["fscript"]),
        ):
            rc = main()
        self.assertEqual(rc, 1)

    def test_action_arguments_preserve_argv_and_status(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            binary = Path(tmpdir) / bundled_binary_name()
            binary.touch()
            with (
                mock.patch("fscript._cli.bundled_binary_path", return_value=binary),
                mock.patch("fscript._cli.ensure_executable") as ensure_exec,
                mock.patch("subprocess.run", return_value=subprocess.CompletedProcess([], 130)) as run,
                mock.patch.object(sys, "argv", ["fscript", "notes", "file with spaces.txt", "--json"]),
            ):
                self.assertEqual(main(), 130)
            ensure_exec.assert_called_once_with(binary)
            run.assert_called_once_with([str(binary), "notes", "file with spaces.txt", "--json"], check=False)


if __name__ == "__main__":
    unittest.main()
