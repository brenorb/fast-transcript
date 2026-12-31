import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from benchmark_asr import check_machine
from report_asr_benchmark import measurement_header


class MachineTest(unittest.TestCase):
    def setUp(self):
        self.machine = dict(hardware="Apple M1", platform="macOS-15.5-arm64",
                            physical_memory_bytes=8 * 1024**3)
        self.record = dict(started_at="2026-01-02T00:00:00Z", hardware="Apple M1",
                           platform="macOS-15.5-arm64",
                           system_resources=dict(physical_memory_bytes=8 * 1024**3))

    def test_header_uses_recorded_values(self):
        self.assertEqual(measurement_header(self.record),
                         "Measured 2026-01-02 on Apple M1 / macOS 15.5 / 8 GiB.")
        del self.record["system_resources"]
        self.assertIn("RAM unrecorded", measurement_header(self.record))

    def test_exact_match(self):
        check_machine(self.machine, "Apple M1", self.record)
        for chip in ("Apple M1 Max", "Apple M5 Max"):
            with self.assertRaisesRegex(ValueError, "Expected"):
                check_machine(dict(self.machine, hardware=chip), "Apple M1")

    def test_resume_without_explicit_target(self):
        for key in self.machine:
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "changed"):
                check_machine(dict(self.machine, **{key: None}), None, self.record)
