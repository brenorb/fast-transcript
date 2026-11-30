import stat
import sys
import re
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
RELEASE_BINARY = ROOT / "target" / "release" / "fscript"
DIST_DIR = ROOT / "dist-pypi"
PACKAGE_VERSION = next(
    line.split('"')[1]
    for line in (ROOT / "Cargo.toml").read_text(encoding="utf-8").splitlines()
    if line.startswith("version = ")
)


def run_cli(binary: Path, *args: str) -> str:
    completed = subprocess.run(
        [str(binary), *args],
        cwd=ROOT,
        check=True,
        text=True,
        capture_output=True,
    )
    return completed.stdout


class ReleaseArtifactTests(unittest.TestCase):
    def test_release_binary_reports_package_version(self) -> None:
        for name in ("fscript",):
            with self.subTest(name=name):
                binary = RELEASE_BINARY.with_name(name)
                self.assertTrue(binary.exists(), f"missing release binary: {binary}")
                self.assertEqual(run_cli(binary, "--version").strip(), f"{name} {PACKAGE_VERSION}")

    def test_wheel_binary_matches_release_binary(self) -> None:
        if not DIST_DIR.exists():
            self.skipTest(
                f"wheel artifact check requires a built wheel directory at {DIST_DIR}"
            )
        wheels = sorted(DIST_DIR.glob(f"fscript-{PACKAGE_VERSION}-*.whl"))
        if not wheels:
            self.skipTest(
                "wheel artifact check requires a built wheel; run "
                "`python scripts/build_pypi_wheel.py --out-dir dist-pypi` first"
            )
        self.assertEqual(
            len(wheels),
            1,
            f"expected exactly one wheel for {PACKAGE_VERSION}, found {wheels}",
        )
        wheel = wheels[0]

        with tempfile.TemporaryDirectory(prefix="fscript-wheel-check-") as tmpdir:
            with zipfile.ZipFile(wheel) as archive:
                entrypoints = next(name for name in archive.namelist() if name.endswith(".dist-info/entry_points.txt"))
                entrypoints = archive.read(entrypoints).decode("utf-8")
                self.assertIn("fscript = fscript._cli:main", entrypoints)
                self.assertEqual([line for line in entrypoints.splitlines() if " = " in line], ["fscript = fscript._cli:main"])
                self.assertFalse(any(member.endswith("/bin/fscriptctl") for member in archive.namelist()))
                if sys.platform == 'darwin':
                    helper = next(member for member in archive.namelist() if member.endswith('/bin/FastTranscriptSpeakers'))
                    extracted = Path(tmpdir) / 'FastTranscriptSpeakers'
                    extracted.write_bytes(archive.read(helper))
                    extracted.chmod(0o755)
                    self.assertEqual(run_cli(extracted, '--version').strip(), 'FastTranscriptSpeakers protocol 1')
                    tag = re.search(r'macosx_(\d+)_(\d+)_(arm64|x86_64)\.whl$', wheel.name)
                    self.assertIsNotNone(tag)
                    target = tuple(map(int, tag.group(1, 2)))
                    for native in (RELEASE_BINARY, extracted):
                        commands = subprocess.check_output(['otool', '-l', str(native)], text=True)
                        minimum = re.search(r'\bminos ([0-9.]+)', commands)[1]
                        self.assertGreaterEqual(target, tuple(map(int, minimum.split('.')[:2])))
                        self.assertEqual(subprocess.check_output(['lipo', '-archs', str(native)], text=True).strip(), tag[3])
                    for name in ('FluidAudio-LICENSE.txt', 'FluidAudio-NOTICE.txt'):
                        member = next(member for member in archive.namelist() if member.endswith('/bin/' + name))
                        self.assertEqual(archive.read(member), (ROOT / 'resources' / name).read_bytes())
                for name in ("fscript",):
                    with self.subTest(name=name):
                        members = [member for member in archive.namelist() if member.endswith(f"/bin/{name}")]
                        self.assertEqual(len(members), 1, f"expected one bundled {name} in {wheel.name}")
                        extracted = Path(tmpdir) / name
                        extracted.write_bytes(archive.read(members[0]))
                        self.assertEqual(extracted.read_bytes(), RELEASE_BINARY.with_name(name).read_bytes())
                        extracted.chmod(extracted.stat().st_mode | stat.S_IXUSR)
                        for flag in ("--version", "--help", "--manual", "--man-page"):
                            self.assertEqual(run_cli(extracted, flag), run_cli(RELEASE_BINARY.with_name(name), flag))


if __name__ == "__main__":
    unittest.main()
