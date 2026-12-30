"""Validate recorded A/B results without requiring the models or the GPU."""

import hashlib
import json
import unittest
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory

from ultra_fingerprint import digest


def rows(filename):
    return [
        json.loads(line)
        for line in (Path(__file__).parent / filename).read_text().splitlines()
    ]


class UltraFingerprint(unittest.TestCase):
    def test_layout_and_content(self):
        def sample(entries):
            header = {"__metadata__": {"first": entries[0][0]}}
            body = bytearray()
            for key, value in entries:
                start = len(body)
                body.extend(value)
                header[key] = {
                    "data_offsets": [start, len(body)],
                    "shape": [len(value)],
                    "dtype": "U8",
                }
            data = json.dumps(header).encode()
            data += b" " * (-len(data) % 8)
            path.write_bytes(len(data).to_bytes(8, "little") + data + body)
            return digest(path)

        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.safetensors"
            pos = ("position", b"xyz")
            weight = ("projection", b"ab")
            base = sample([pos, weight])
            self.assertEqual(base, sample([weight, pos]))
            self.assertEqual(base["count"], 2)
            self.assertEqual(base["position"], hashlib.sha256(pos[1]).hexdigest())
            changed = sample([("position", b"xyZ"), weight])
            self.assertEqual(changed["without_position"], base["without_position"])
            self.assertNotEqual(changed["all"], base["all"])
            self.assertNotEqual(changed["position"], base["position"])
            other = sample([pos, ("projection", b"aB")])
            self.assertNotEqual(other["without_position"], base["without_position"])
            self.assertEqual(other["position"], base["position"])
            path.write_bytes(path.read_bytes()[:-1])
            with self.assertRaises(ValueError):
                digest(path)


class PairedReplay(unittest.TestCase):
    def test_original_cli_on_same_lecture(self):
        from statistics import median

        runs = rows("ultra-m5/history.jsonl")
        control = next(
            r for r in rows("ultra-m5/paired.jsonl")
            if r["variant"] == "bands" and r["case"] is None
        )
        self.assertEqual([r["variant"] for r in runs], ["v0.1.0", "bands", "bands", "v0.1.0"] * 2)
        self.assertEqual([(r["trial"], r["order"]) for r in runs],
                         [(n, i) for n in range(1, 5) for i in (1, 2)])
        for r in runs:
            for k in ("device", "macos", "audio_sha256", "audio_s"):
                self.assertEqual(r[k], control[k])
            self.assertEqual(r["last_end_s"], r["audio_s"])
            self.assertGreater(r["tree_peak_bytes"], 0)
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            if r["variant"] == "bands":
                for k in ("commit", "cli_sha256", "text_sha256"):
                    self.assertEqual(r[k], control[k])
            else:
                self.assertEqual(r["commit"], "16e21bcd7e17ae7c02529cb3c5a800bbb06583b4")
        for variant, wall, peak in [("v0.1.0", 64.402, 3659.7), ("bands", 3.499, 625.0)]:
            group = [r for r in runs if r["variant"] == variant]
            for key in ("cli_sha256", "text_sha256"):
                self.assertEqual(len({r[key] for r in group}), 1)
            self.assertEqual(round(median(r["wall_s"] for r in group), 3), wall)
            self.assertEqual(round(median(r["tree_peak_bytes"] for r in group) / 2**20, 1), peak)

    def test_whisper_lane_timings(self):
        from bench_paired import TED, WHISPER, controls, validate

        data = rows("ultra-m1/whisper-lanes.jsonl")
        self.assertEqual([r["lanes"] for r in data], [1, 8, 8, 1] * 2)
        refs, _ = controls("Apple M1", "Apple M1")
        for n in (1, 8):
            group = [r for r in data if r["lanes"] == n]
            self.assertEqual([r["trial"] for r in group], [1, 2, 3, 4])
            for r in group:
                self.assertEqual(r["model_sha256"], WHISPER["whisper-base.en"])
                self.assertEqual(r["audio_sha256"], refs[TED, "whisper-base.en"]["audio_sha256"])
                validate(r, group[0] if n == 1 else refs[TED, "whisper-base.en"])
                self.assertGreater(r["encoder_s"], 0)
                self.assertGreater(r["decoder_s"], 0)
                self.assertLess(r["encoder_s"] + r["decoder_s"], r["wall_s"])
                self.assertAlmostEqual(r["wer"], r["errors"] / r["reference_words"])

    def test_recorded_m1_session(self):
        self.check_session("ultra-m1", "Apple M1")

    def test_recorded_m5_session(self):
        self.check_session("ultra-m5", "Apple M5 Max")

    def check_session(self, folder, device):
        from bench_paired import PT, TED, control_for, controls, orders, validate

        recorded = rows(f"{folder}/paired.jsonl")
        sequence = [
            (case, i, j, label)
            for case in (TED, PT, None)
            for i, group in enumerate(orders(case), 1)
            for j, label in enumerate(group, 1)
        ]
        self.assertEqual(len(recorded), 68)
        self.assertEqual(
            [(r["case"], r["trial"], r["order"], r["variant"]) for r in recorded],
            sequence,
        )
        refs, weights = controls(device, device)
        for key in ("worker_sha256", "cli_sha256", "helper_sha256"):
            self.assertEqual(len({r[key] for r in recorded}), 1)
        previous = None
        for r in recorded:
            self.assertEqual(r["commit"], "5409536d103d33b971d964fa67896d07b0b0e77d")
            arm = control_for(r["variant"])
            validate(r, refs[r["case"], arm])
            self.assertEqual(r["model_sha256"], weights[arm])
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            start = datetime.fromisoformat(r["started_at"])
            self.assertIsNotNone(start.utcoffset())
            if previous:
                self.assertLessEqual(previous, start)
            previous = datetime.fromisoformat(r["finished_at"])
            self.assertLess(start, previous)

    def test_m1_resident_schedules(self):
        self.check_resident("ultra-m1")

    def test_m5_resident_schedules(self):
        self.check_resident("ultra-m5")

    def check_resident(self, folder):
        from bench_paired import PT, TED

        recorded = rows(f"{folder}/paired-resident.jsonl")
        stock = {r["case"]: r for r in rows(f"{folder}/paired.jsonl") if r["variant"] == "q4"}
        self.assertEqual(len(recorded), 64)
        for case in (TED, PT):
            sample = [r for r in recorded if r["case"] == case]
            for field in ("encoder_sha256", "trace_sha256", "batch_s"):
                self.assertEqual(len({r[field] for r in sample}), 1)
            for r in sample:
                for key in ("device", "commit", "worker_sha256", "audio_sha256", "model_sha256"):
                    self.assertEqual(r[key], stock[case][key])
                self.assertAlmostEqual(r["wall_s"], r["encoder_s"] + r["decoder_s"])
                self.assertGreater(r["mlx_peak_bytes"], 0)
            self.assertCountEqual(
                [(r["experiment"], r["trial"], r["variant"]) for r in sample],
                [(mode, i, arm) for mode in ("compact", "bands")
                 for i in range(1, 9) for arm in ("q4", mode)],
            )

    def test_balanced_position_and_predecessor(self):
        from itertools import pairwise, permutations

        from bench_paired import PT, TED, WHISPER, orders

        for case in (TED, PT, None):
            arms = ["fp16", "q4", "compact", "bands"]
            if case == TED:
                arms.extend(WHISPER)
            rounds = orders(case)
            self.assertEqual(len(rounds), len(arms))
            for group in [*rounds, *zip(*rounds)]:
                self.assertCountEqual(group, arms)
            self.assertCountEqual(
                [pair for group in rounds for pair in pairwise(group)],
                permutations(arms, 2),
            )

    def test_recorded_fp16_pairs(self):
        from bench_paired import PT, TED, controls, orders, validate

        refs, weights = controls("Apple M1", "Apple M1")
        trials = rows("ultra-m1/fp16.jsonl")
        for series, cases, count in [("all", [TED, PT, None], 4), ("lecture", [None], 6)]:
            selected = [r for r in trials if r["series"] == series]
            expected = [
                (case, i, j, label)
                for case in cases
                for i, group in enumerate(orders(case, count), 1)
                for j, label in enumerate(group, 1)
            ]
            self.assertEqual(
                [(r["case"], r["trial"], r["order"], r["variant"]) for r in selected],
                expected,
            )
            self.assertEqual(len({r["runner_sha256"] for r in selected}), 1)
        self.assertEqual(len(trials), 36)
        self.assertEqual(len({r["worker_sha256"] for r in trials}), 1)
        self.assertEqual(len({r["cli_sha256"] for r in trials}), 1)
        for r in trials:
            self.assertEqual(r["commit"], "7f0f04087405ad5d2b13f58e031f3ada25b6b532")
            self.assertEqual(r["model_sha256"], weights["fp16"])
            validate(r, refs[r["case"], "fp16"])
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            self.assertGreater(r["encoder_s"], 0)
            self.assertLess(datetime.fromisoformat(r["started_at"]),
                            datetime.fromisoformat(r["finished_at"]))

    def test_fp16_pairs(self):
        from bench_paired import TED, control_for, orders

        pair = ["fp16", "mapped-fp16"]
        for case in (TED, None):
            self.assertEqual(orders(case, 4), [pair, pair[::-1]] * 2)
        self.assertEqual(control_for("mapped-fp16"), "fp16")

    def test_launch_resets_worker_and_selects_weights(self):
        import os
        from unittest.mock import patch

        from bench_paired import launch

        weights = {"q4": "packed", "fp16": "dense"}
        with patch.dict(os.environ), patch("bench_paired.trial") as run:
            for label, mode, model, path in (
                ("bands", "bands", "ultra", "packed"),
                ("mapped-fp16", "fp16", "ultra", "dense"),
                ("fp16", "0", "ultra", "dense"),
                ("compact", "compact", "ultra", "packed"),
                ("q4", "0", "ultra", "packed"),
                ("whisper-base.en", "0", "whisper-base.en", None),
                ("whisper-small.en", "0", "whisper-small.en", None),
            ):
                launch(label, weights, "cli", "wav", 30)
                self.assertEqual(os.environ["FSCRIPT_ULTRA_WIDE"], mode)
                run.assert_called_with("cli", "wav", model, 8, path, 30, None, wrapper=())

    def test_chip_and_precision_specific_controls(self):
        from bench_paired import PT, TED, control_for, controls, orders, validate

        m1 = "Apple M1"
        m5 = "Apple M5 Max"
        with self.assertRaisesRegex(ValueError, "detected Apple M5 Max"):
            controls(m5, m1)
        refs, weights = controls(m1, m1)
        other, other_weights = controls(m5, m5)
        self.assertNotEqual(weights["q4"], other_weights["q4"])
        self.assertEqual(weights["fp16"], other_weights["fp16"])
        for case in (TED, PT, None):
            for label in orders(case)[0]:
                arm = control_for(label)
                self.assertIn(arm, weights)
                ref = refs[case, arm]
                validate({**ref, "case": case, "variant": label}, ref)
                with self.assertRaisesRegex(ValueError, "device"):
                    validate({**other[case, arm], "case": case}, ref)
        for label in ("bands", "compact"):
            self.assertEqual(control_for(label), "q4")
            for case in (PT, None):
                ref = refs[case, "q4"]
                for key in ("text_sha256", "segments_sha256", "steps", "joint_calls"):
                    with self.assertRaisesRegex(ValueError, key):
                        validate({**ref, "case": case, "variant": label, key: None}, ref)


class UltraM1Results(unittest.TestCase):
    commit = "1a7dfef8fb96a6a536a4e82e8cb0cea795602425"

    def test_m1_ted_experiments(self):
        refs = {
            r["variant"]: r
            for r in rows("ultra-m1/trials.jsonl")
            if r.get("case") == "en-ted-ken-robinson"
        }
        for name, count in (("ab", 15), ("unpack", 6)):
            trials = rows(f"ultra-m1/{name}.jsonl")
            self.assertEqual(len(trials), count)
            groups = {}
            for row in trials:
                ref = refs[row["variant"]]
                for field in ("commit", "audio_sha256", "lanes", "text_sha256", "segments_sha256"):
                    self.assertEqual(row[field], ref[field], field)
                self.assertEqual(row["modified_worker"], row["mode"] != "stock")
                self.assertAlmostEqual(row["rtfx"], row["audio_s"] / row["wall_s"])
                key = row["variant"], row["mode"], row["worker_sha256"]
                groups.setdefault(key, []).append(row["trial"])
            for trials in groups.values():
                self.assertEqual(sorted(trials), [1, 2, 3])

        whisper = rows("ultra-m1/whisper.jsonl")
        self.assertEqual(len(whisper), 3)
        for row in whisper:
            self.assertEqual(row["text_sha256"], refs["whisper-base.en"]["text_sha256"])
            self.assertGreater(row["encoder_s"], 0)
            self.assertLess(row["encoder_s"] + row["decoder_s"], row["helper_s"])

        traces = {}
        for name, count in (("stages", 6), ("tune", 48)):
            probes = rows(f"ultra-m1/{name}.jsonl")
            self.assertEqual(len(probes), count)
            for row in probes:
                self.assertEqual(row["commit"], self.commit)
                self.assertEqual(row["audio_s"], 220.86)
                self.assertEqual(traces.setdefault(row["variant"], row["trace"]), row["trace"])
        self.assertEqual(set(traces), {"fp16", "q4"})

        projections = rows("ultra-m1/projections.jsonl")
        self.assertEqual(len(projections), 162)
        for row in projections:
            self.assertEqual(row["commit"], self.commit)
            self.assertGreater(row["wall_s"], 0)
            if row["shape"][0] == 4:
                self.assertEqual(row["max_diff"], 0)

    def test_projection_drift_on_full_lecture(self):
        from bench_wide import check_portuguese

        controls = {
            r["case"]: r
            for r in rows("ultra-m5/ab.jsonl")
            if r["variant"] == "q4" and r["mode"] == "stock"
        }
        trials = rows("ultra-m5/position.jsonl")
        self.assertCountEqual(
            [(r["case"], r["projection"]) for r in trials],
            [(case, arm) for case in controls for arm in ("stock", "cpu32")],
        )
        for r in trials:
            case = r["case"]
            ref = controls[case]
            self.assertEqual(r["audio_sha256"], ref["audio_sha256"])
            changed = r["projection"] == "cpu32"
            for field, expected in [
                ("text_sha256", changed and case is None),
                ("segments_sha256", changed and case != "pt-5min"),
            ]:
                self.assertEqual(r[field] != ref[field], expected)
            self.assertEqual(r["errors"], ref.get("errors"))
            if case == "en-ted-ken-robinson":
                continue
            if case is None and changed:
                with self.assertRaisesRegex(ValueError, "Cozinha de Pedra"):
                    check_portuguese(r["audio_sha256"], case, r, device=r["device"])
            else:
                check_portuguese(r["audio_sha256"], case, r, device=r["device"])

    def test_matched_m1_replay(self):
        from bench_wide import check_portuguese

        refs = {
            (r["audio_sha256"], r["variant"]): r
            for r in rows("ultra-m1/trials.jsonl")
        }
        for name, count in (("ab", 72), ("whisper", 3), ("stages", 6)):
            local = rows(f"ultra-m1/matched/{name}.jsonl")
            peer = rows(f"ultra-m5/{name}.jsonl")
            self.assertEqual((len(local), len(peer)), (count, count))

            def key(r):
                return r["audio_sha256"], r["trial"], r.get("order"), r.get("variant")

            by_key = {key(r): r for r in peer}
            self.assertCountEqual(map(key, local), by_key.keys())
            for r in local:
                other = by_key[key(r)]
                self.assertEqual(r["device"], "Apple M1")
                self.assertLess(
                    datetime.fromisoformat(r["started_at"]),
                    datetime.fromisoformat(r["finished_at"]),
                )
                for field in (
                    "commit", "candidate_commit", "runner_sha256", "worker_sha256",
                    "template_sha256", "instrumented_sha256", "lanes", "audio_s", "mode",
                ):
                    self.assertEqual(r.get(field), other.get(field), field)
                if name == "stages":
                    self.assertEqual(set(r["stage"]), set(other["stage"]))
                    self.assertGreater(r["normal"], 0)
                    self.assertGreater(r["profile"], 0)
                    continue
                variant = r.get("variant", "whisper-base.en")
                if variant != "q4":
                    self.assertEqual(r["model_sha256"], other["model_sha256"])
                ref = refs[r["audio_sha256"], variant]
                for field in ("text_sha256", "segments_sha256", "errors", "wer"):
                    self.assertEqual(r.get(field), ref.get(field), field)
                if name == "whisper":
                    self.assertEqual(r["limited"], 0)
                    self.assertGreater(r["encoder_s"], 0)
                    continue
                self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
                self.assertGreater(r["tree_peak_bytes"], 0)
                if variant == "q4" and r["case"] in ("pt-5min", None):
                    check_portuguese(r["audio_sha256"], r["case"], r, device=r["device"])

    def test_matched_m1_runs(self):
        variants = {"fp16", "q4", "whisper-base.en", "whisper-small.en"}

        def key(row):
            return row["audio_sha256"], row["variant"], row["trial"]

        reference = {
            key(r): r
            for r in rows("ultra-v2.jsonl")
            if r["variant"] in variants and r["audio_s"] in (1139.11, 1787.58825, 300.032)
        }
        runs = rows("ultra-m1/trials.jsonl")
        self.assertEqual(len(runs), 40)
        self.assertCountEqual(map(key, runs), reference.keys())
        outputs = {}
        for r in runs:
            self.assertEqual(r["device"], "Apple M1")
            self.assertEqual(r["commit"], self.commit)
            start = datetime.fromisoformat(r["run_started_at"])
            end = datetime.fromisoformat(r["run_finished_at"])
            self.assertIsNotNone(start.utcoffset())
            self.assertLessEqual(datetime.fromisoformat(r["committed_at"]), start)
            self.assertLess(start, end)
            for field in ("audio_s", "model", "runtime", "lanes", "reference_words"):
                self.assertEqual(r.get(field), reference[key(r)].get(field), field)
            self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
            self.assertGreater(r["tree_peak_bytes"], 0)
            self.assertLessEqual(r["last_segment_s"], r["audio_s"])
            if "reference_words" in r:
                self.assertAlmostEqual(r["wer"], r["errors"] / r["reference_words"])
            else:
                self.assertNotIn("wer", r)
            # Text can differ across GPUs. Check repeats on the same chip.
            hashes = r["text_sha256"], r["segments_sha256"]
            self.assertEqual(outputs.setdefault(key(r)[:2], hashes), hashes)


class MatchedM5Tests(unittest.TestCase):
    def test_m5_trials(self):
        import hashlib

        root = Path(__file__).parent / "ultra-m5"

        def sha(name):
            return hashlib.sha256((root / name).read_bytes()).hexdigest()

        refs = {(r["audio_sha256"], r["variant"]): r for r in rows("ultra-v2.jsonl")}
        modes = {r["mode"]: r["worker_sha256"] for r in rows("ultra-m1/ab.jsonl")}
        trials = rows("ultra-m5/ab.jsonl")
        stages = rows("ultra-m5/stages.jsonl")
        helper = rows("ultra-m5/whisper.jsonl")
        self.assertEqual((len(trials), len(stages), len(helper)), (72, 6, 3))
        for r in trials + helper + stages:
            self.assertEqual(r["commit"], UltraM1Results.commit)
            self.assertEqual(
                r["candidate_commit"], "23ea3e4dd8e663dba57554cb3d1c6f5c3f2f0593"
            )
            self.assertEqual((r["device"], r["lanes"]), ("Apple M5 Max", 8))
            start, end = [
                datetime.fromisoformat(r[k]) for k in ("started_at", "finished_at")
            ]
            self.assertIsNotNone(start.tzinfo)
            self.assertGreater(end, start)
            self.assertEqual(
                r["runner_sha256"], sha("stages.py" if "profile" in r else "matched.py")
            )
        for r in trials + helper:
            ref = refs[r["audio_sha256"], r.get("variant", "whisper-base.en")]
            for field in (
                "audio_s",
                "text_sha256",
                "segments_sha256",
                "errors",
                "reference_words",
                "wer",
            ):
                self.assertEqual(r.get(field), ref.get(field), field)
            self.assertTrue(r["match_segments"])
            self.assertGreater(r["encoder_s"], 0)
            self.assertGreater(r["decoder_s"], 0)
        self.assertEqual([r["trial"] for r in helper], [1, 2, 3])
        for r in helper:
            self.assertEqual(r["template_sha256"], sha("metal_main.blood.in"))
            self.assertEqual(r["limited"], 0)
            self.assertGreater(r["helper_s"], r["encoder_s"] + r["decoder_s"])
        order = [
            ("fp16", "stock"),
            ("fp16", "batch8"),
            ("q4", "stock"),
            ("q4", "cache128"),
        ]
        for case in ("pt-5min", "en-ted-ken-robinson", None):
            for trial in range(1, 7):
                sample = [
                    r for r in trials if r["case"] == case and r["trial"] == trial
                ]
                self.assertEqual([r["order"] for r in sample], [1, 2, 3, 4])
                self.assertEqual(
                    [(r["variant"], r["mode"]) for r in sample],
                    order if trial % 2 else order[::-1],
                )
                for r in sample:
                    self.assertEqual(r["worker_sha256"], modes[r["mode"]])
                    self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
                    self.assertGreater(r["tree_peak_bytes"], 0)
                    self.assertTrue(r["match_text"])
        for variant in ("fp16", "q4"):
            sample = [r for r in stages if r["variant"] == variant]
            self.assertEqual([r["trial"] for r in sample], [1, 2, 3])
            self.assertEqual(
                len({r["model_sha256"] for r in trials if r["variant"] == variant}), 1
            )
            for key in ("encoder_sha256", "trace"):
                self.assertEqual(len({r[key] for r in sample}), 1)
            for r in sample:
                self.assertEqual(r["audio_s"], 220.86)
                self.assertEqual(r["worker_sha256"], modes["stock"])
                self.assertEqual(
                    set(r["stage"]), set(rows("ultra-m1/stages.jsonl")[0]["stage"])
                )
                self.assertGreater(r["normal"], 0)
                self.assertGreater(sum(r["stage"].values()), 0.95 * r["profile"])
                self.assertLessEqual(sum(r["stage"].values()), r["profile"])


class UltraMemoryResults(unittest.TestCase):
    def test_portuguese_performance_guard(self):
        from bench_wide import check_portuguese

        refs = {
            r.get("case"): r for r in rows("ultra-v2.jsonl") if r["variant"] == "q4"
        }
        for case in ("pt-15s", "pt-5min", None):
            row = refs[case]
            digest = row["audio_sha256"]
            check_portuguese(digest, case, row)
            for field in ("text_sha256", "segments_sha256"):
                # Keep word count and WER unchanged. Timing and punctuation
                # changes still need review even if the score is identical.
                changed = dict(row, **{field: "0" * 64})
                with self.subTest(case=case, field=field):
                    with self.assertRaisesRegex(ValueError, field):
                        check_portuguese(digest, None, changed)
                    if case:
                        with self.assertRaisesRegex(ValueError, field):
                            check_portuguese("rewrapped", case, changed)
        check_portuguese("unrelated", None, {})
        check_portuguese(
            refs["en-librispeech-50"]["audio_sha256"], "en-librispeech-50", {}
        )

    def test_portuguese_m1_references(self):
        from bench_wide import check_portuguese

        for file, device, other in (
            ("ultra-m1/trials.jsonl", "Apple M1", "Apple M5 Max"),
            ("ultra-v2.jsonl", "Apple M5 Max", "Apple M1"),
        ):
            refs = {r.get("case"): r for r in rows(file) if r["variant"] == "q4"}
            for case in (None, "pt-5min"):
                row = refs[case]
                digest = row["audio_sha256"]
                check_portuguese(digest, case, row, device=device)
                with self.assertRaisesRegex(ValueError, "text_sha256"):
                    check_portuguese(digest, case, row, device=other)
                with self.assertRaisesRegex(ValueError, "segments_sha256"):
                    check_portuguese(
                        digest, case, dict(row, segments_sha256="0" * 64), device=device
                    )
        short = refs["pt-15s"]
        with self.assertRaisesRegex(ValueError, "text_sha256"):
            check_portuguese(short["audio_sha256"], None, {}, device="Apple M1")

    def test_parallel_load(self):
        runs = rows("ultra-startup.jsonl")
        self.assertEqual(len(runs), 76)
        refs = {
            (r["audio_sha256"], r["model"]): r
            for r in rows("ultra-wide.jsonl")
            if r["variant"] != "wide"
        }
        self.assertEqual(len(refs), 9)
        for key, prior in refs.items():
            count = {"pt-15s": 12, "pt-5min": 6}.get(prior["case"], 4)
            labels = (
                ["q4", "parallel"] if prior["model"] == "ultra" else [prior["model"]]
            )
            for label in labels:
                sample = [
                    r
                    for r in runs
                    if r["audio_sha256"] == key[0] and r["variant"] == label
                ]
                self.assertEqual(
                    sorted(r["trial"] for r in sample), list(range(1, count + 1))
                )
                for row in sample:
                    self.assertEqual(row["model"], key[1])
                    for field in (
                        "case",
                        "device",
                        "audio_s",
                        "text_sha256",
                        "segments_sha256",
                        "last_segment_s",
                        "errors",
                        "reference_words",
                        "words",
                        "lanes",
                        "steps",
                        "joint_calls",
                    ):
                        self.assertEqual(row.get(field), prior.get(field), field)
                    for field in (
                        "load_s",
                        "wall_s",
                        "cpu_s",
                        "tree_peak_bytes",
                        "tree_rss_peak_bytes",
                        "samples",
                    ):
                        self.assertGreater(row[field], 0)
                    self.assertLess(row["load_s"], row["wall_s"])
                    self.assertAlmostEqual(row["rtfx"], row["audio_s"] / row["wall_s"])
                    if "errors" in prior:
                        self.assertAlmostEqual(
                            row["wer"], prior["errors"] / prior["reference_words"]
                        )
                    else:
                        self.assertNotIn("wer", row)

    def test_coreml_offline_probe(self):
        root = Path(__file__).parent / "ultra-coreml"
        runs = rows("ultra-coreml/trials.jsonl")
        controls = {
            r.get("case"): r for r in rows("ultra-v2.jsonl") if r["variant"] == "q4"
        }
        self.assertEqual(len(runs), 36)
        for key, filename in (
            ("probe_sha256", "worker.py"),
            ("bridge_sha256", "bridge.mm"),
        ):
            self.assertEqual(
                {r[key] for r in runs},
                {hashlib.sha256((root / filename).read_bytes()).hexdigest()},
            )
        for key in ("worker_sha256", "model_sha256"):
            self.assertEqual(
                {r[key] for r in runs}, {r[key] for r in rows("ultra-bands.jsonl")}
            )
        for case in ("en-ted-ken-robinson", "pt-5min", None):
            ref = controls[case]
            for mode in ("q4", "coreml"):
                arm = [r for r in runs if r["case"] == case and r["variant"] == mode]
                self.assertCountEqual([r["trial"] for r in arm], range(1, 7))
                for key in ("text_sha256", "segments_sha256", "words", "steps"):
                    self.assertEqual(len({r[key] for r in arm}), 1)
                for r in arm:
                    first = (r["trial"] % 2 == 1) == (mode == "q4")
                    self.assertEqual(r["order"], 1 if first else 2)
                    for key in ("device", "audio_sha256", "audio_s", "lanes"):
                        self.assertEqual(r[key], ref[key])
                    self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
                    self.assertGreater(r["tree_peak_bytes"], 0)
                    self.assertGreater(r["encoder_s"], 0)
                    self.assertEqual(
                        r["same_text"], r["text_sha256"] == ref["text_sha256"]
                    )
                    self.assertEqual(
                        r["same_segments"],
                        r["segments_sha256"] == ref["segments_sha256"],
                    )
                    if mode == "q4":
                        self.assertTrue(r["same_text"] and r["same_segments"])
                        self.assertEqual(r.get("errors"), ref.get("errors"))
                    if case:
                        self.assertEqual(r["reference_words"], ref["reference_words"])
                        self.assertEqual(
                            r["errors"],
                            r["insertions"] + r["substitutions"] + r["deletions"],
                        )
                        self.assertEqual(
                            r["words"] - r["reference_words"],
                            r["insertions"] - r["deletions"],
                        )
                        self.assertAlmostEqual(
                            r["wer"], r["errors"] / r["reference_words"]
                        )
                    else:
                        self.assertNotIn("wer", r)
                        # This historical trial changed a word outside the short clip.
                        if mode == "coreml":
                            self.assertFalse(r["same_text"])

    def test_compact_encoder(self):
        self.check_schedules("compact", ("q4", "wide", "compact"))

    def test_band_encoder(self):
        self.check_schedules("bands", ("q4", "compact", "bands"))

        batches = rows("ultra-bands-frames.jsonl")
        self.assertEqual(len(batches), 20)
        self.assertEqual(
            {r["sha256"] for r in batches},
            {r["audio_sha256"] for r in rows("ultra-bands.jsonl")},
        )
        self.assertEqual(sum(b["frames"] for b in batches), 43479)
        self.assertEqual(
            len({(b["sha256"], b["batch"]) for b in batches}), len(batches)
        )
        for b in batches:
            self.assertEqual(b["changes"], 0)
            self.assertEqual(b["control"], b["bands"])
            self.assertEqual(sum(b["bands"]["lengths"]), b["frames"])

    def check_schedules(self, candidate, modes):
        from bench_wide import check_portuguese

        refs = {
            r["audio_sha256"]: r for r in rows("ultra-v2.jsonl") if r["variant"] == "q4"
        }
        runs = rows(f"ultra-{candidate}.jsonl")
        self.assertEqual(len(runs), 90)
        self.assertEqual(len({r["worker_sha256"] for r in runs}), 1)
        self.assertEqual(
            {r["model_sha256"] for r in runs},
            {
                r["model_sha256"]
                for r in rows("ultra-m5/ab.jsonl")
                if r["variant"] == "q4"
            },
        )
        for key, ref in refs.items():
            sample = [r for r in runs if r["audio_sha256"] == key]
            self.assertEqual(len(sample), 18)
            for mode in modes:
                arm = [r for r in sample if r["variant"] == mode]
                self.assertCountEqual([r["trial"] for r in arm], range(1, 7))
                self.assertCountEqual([r["order"] for r in arm], [1, 2, 3] * 2)
            for r in sample:
                self.assertEqual(r["device"], "Apple M5 Max")
                self.assertEqual(r["lanes"], 8)
                self.assertGreater(r["tree_peak_bytes"], 0)
                self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
                for k in (
                    "text_sha256",
                    "segments_sha256",
                    "steps",
                    "joint_calls",
                    "errors",
                    "last_segment_s",
                    "reference_words",
                    "case",
                    "audio_s",
                ):
                    self.assertEqual(r.get(k), ref.get(k), k)
                check_portuguese(key, r["case"], r, device=r["device"])

        resident = rows(f"ultra-{candidate}-warm.jsonl")
        self.assertEqual(len(resident), 32)
        for case in ("en-ted-ken-robinson", "pt-5min"):
            batch = [r for r in resident if r["case"] == case]
            for mode in ("q4", candidate):
                self.assertCountEqual(
                    [r["trial"] for r in batch if r["variant"] == mode], range(1, 9)
                )
            self.assertEqual(
                {r["worker_sha256"] for r in batch}, {r["worker_sha256"] for r in runs}
            )
            for field in ("encoder_sha256", "trace_sha256"):
                self.assertEqual(len({r[field] for r in batch}), 1)

        allocations = rows(f"ultra-{candidate}-allocations.jsonl")
        self.assertCountEqual(
            [(r["case"], r["variant"]) for r in allocations],
            [
                (case, label)
                for case in ("en-ted-ken-robinson", "pt-5min", None)
                for label in modes
            ],
        )
        for r in allocations:
            ref = refs[r["audio_sha256"]]
            for k in ("text_sha256", "segments_sha256"):
                self.assertEqual(r[k], ref[k])
            for k in ("samples", "mlx_peak", "metal_peak"):
                self.assertGreater(r[k], 0)

    def test_wide_encoder(self):
        runs = rows("ultra-wide.jsonl")
        self.assertEqual(len(runs), 56)
        prior = {
            r["audio_sha256"]: r for r in rows("ultra-v2.jsonl") if r["variant"] == "q4"
        }
        for audio, ref in prior.items():
            sample = [r for r in runs if r["audio_sha256"] == audio]
            versions = ["q4", "wide"]
            if (ref.get("case") or "").startswith("en-"):
                versions.extend(["whisper-base.en", "whisper-small.en"])
            self.assertEqual(len(sample), 4 * len(versions))
            for version in versions:
                same = [r for r in sample if r["variant"] == version]
                self.assertEqual(sorted(r["trial"] for r in same), [1, 2, 3, 4])
                for r in same:
                    self.assertEqual(r["audio_s"], ref["audio_s"])
                    self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
                    self.assertGreater(r["tree_peak_bytes"], 0)
                    self.assertGreater(r["samples"], 0)
                    if "errors" in ref:
                        self.assertAlmostEqual(
                            r["wer"], r["errors"] / r["reference_words"]
                        )
                    else:
                        self.assertNotIn("wer", r)
                    if version in ("q4", "wide"):
                        for key in (
                            "text_sha256",
                            "segments_sha256",
                            "last_segment_s",
                            "steps",
                            "joint_calls",
                        ):
                            self.assertEqual(r[key], ref[key], key)
        warm = rows("ultra-wide-warm.jsonl")
        self.assertEqual(len(warm), 48)
        for case in ("en-ted-ken-robinson", "pt-5min"):
            sample = [r for r in warm if r["case"] == case]
            for key in ("encoder_sha256", "trace_sha256", "batch_s"):
                self.assertEqual(len({r[key] for r in sample}), 1)
            for variant in ("wide", "q4"):
                self.assertEqual(
                    sorted(r["trial"] for r in sample if r["variant"] == variant),
                    list(range(1, 13)),
                )
            for r in sample:
                self.assertGreater(r["mlx_peak_bytes"], 0)
                self.assertAlmostEqual(r["wall_s"], r["encoder_s"] + r["decoder_s"])
        probes = rows("ultra-wide-allocations.jsonl")
        self.assertEqual(len(probes), 6)
        for probe in probes:
            self.assertEqual(
                probe["text_sha256"], prior[probe["audio_sha256"]]["text_sha256"]
            )
            for key in ("samples", "metal", "mlx_peak"):
                self.assertGreater(probe[key], 0)

    def test_mapped_weights_and_fused_encoder(self):
        runs = rows("ultra-v2.jsonl")
        self.assertEqual(len(runs), 102)
        inputs = {r["audio_sha256"] for r in runs}
        self.assertEqual(len(inputs), 5)
        for audio in inputs:
            sample = [r for r in runs if r["audio_sha256"] == audio]
            case = sample[0].get("case", "")
            n = {"en-ted-ken-robinson": 6, "en-librispeech-50": 3}.get(case, 4)
            self.assertEqual(len(sample), n * (6 if case.startswith("en-") else 4))
            for pair in [("baseline", "fp16"), ("baseline-q4", "q4")]:
                for version in pair:
                    self.assertEqual(
                        sorted(r["trial"] for r in sample if r["variant"] == version),
                        list(range(1, n + 1)),
                    )
                same = [r for r in sample if r["variant"] in pair]
                for field in (
                    "text_sha256",
                    "segments_sha256",
                    "steps",
                    "joint_calls",
                    "last_segment_s",
                ):
                    self.assertEqual(len({r[field] for r in same}), 1, field)
            for row in sample:
                self.assertGreater(row["tree_rss_peak_bytes"], 0)
                self.assertGreater(row["tree_peak_bytes"], 0)
                self.assertAlmostEqual(row["rtfx"], row["audio_s"] / row["wall_s"])
        warm = rows("ultra-v2-warm.jsonl")
        self.assertEqual(len(warm), 96)
        for case in ("en-ted-ken-robinson", "pt-5min"):
            for pair in [("baseline", "fp16"), ("baseline-q4", "q4")]:
                sample = [r for r in warm if r["case"] == case and r["variant"] in pair]
                self.assertEqual(len(sample), 24)
                self.assertEqual(len({r["trace_sha256"] for r in sample}), 1)
        for score in rows("ultra-v2-edits.jsonl"):
            matched = [r for r in runs if r["text_sha256"] == score["text_sha256"]]
            self.assertTrue(matched)
            self.assertEqual({v["errors"] for v in matched}, {score["errors"]})
            self.assertEqual(
                score["errors"],
                score["insertions"] + score["deletions"] + score["substitutions"],
            )
            self.assertEqual(
                score["words"] - score["reference_words"],
                score["insertions"] - score["deletions"],
            )
        for probe in rows("ultra-v2-allocations.jsonl"):
            self.assertGreater(probe["metal"], 0)
            self.assertIn(
                probe["text_sha256"],
                {v["text_sha256"] for v in runs if v["variant"] == probe["variant"]},
            )

    def test_paired_recordings(self):
        runs = rows("ultra-memory.jsonl")
        self.assertEqual(len(runs), 67)
        inputs = {r["audio_sha256"] for r in runs}
        self.assertEqual(len(inputs), 5)
        for audio in inputs:
            sample = [r for r in runs if r["audio_sha256"] == audio]
            expected = {"baseline", "fp16", "q4"}
            if sample[0].get("case", "").startswith("en-"):
                expected.update({"whisper-base.en", "whisper-small.en"})
            for k in expected:
                trials = [r for r in sample if r["variant"] == k]
                count = 5 if sample[0].get("case") == "en-ted-ken-robinson" else 3
                self.assertEqual(
                    sorted(r["trial"] for r in trials), list(range(1, count + 1))
                )
                for r in trials:
                    self.assertGreater(r["tree_peak_bytes"], 0)
                    self.assertGreater(r["process_peak_bytes"], 0)
                    self.assertGreater(r["samples"], 0)
                    self.assertAlmostEqual(r["rtfx"], r["audio_s"] / r["wall_s"])
                    if r.get("case"):
                        self.assertAlmostEqual(
                            r["wer"], r["errors"] / r["reference_words"]
                        )
                    else:
                        self.assertNotIn("wer", r)
            original = [r for r in sample if r["variant"] in ("baseline", "fp16")]
            for field in ("text_sha256", "segments_sha256", "steps", "joint_calls"):
                self.assertEqual(len({r[field] for r in original}), 1, field)

    def test_resident_traces_and_allocation_probes(self):
        warm = rows("ultra-memory-warm.jsonl")
        self.assertEqual(len(warm), 54)
        for case in ("en-ted-ken-robinson", "pt-5min"):
            sample = [r for r in warm if r["case"] == case]
            self.assertEqual(len(sample), 27)
            self.assertEqual(
                len({r["trace_sha256"] for r in sample if r["variant"] != "q4"}), 1
            )
        runs = rows("ultra-memory.jsonl")
        for probe in rows("ultra-allocations.jsonl"):
            self.assertGreater(probe["metal"], 0)
            self.assertIn(
                probe["text_sha256"],
                {r["text_sha256"] for r in runs if r["variant"] == probe["variant"]},
            )


if __name__ == "__main__":
    unittest.main()
