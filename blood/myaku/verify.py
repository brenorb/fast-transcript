"""Reject incomplete trial sets, silent fallback and drift from the Q4 v2 transcripts."""

import json
import math
import statistics as stats
import sys
from pathlib import Path

MODES = ["mac-base", "mac-serial", "mac-task", "serial", "threads", "fibers"]
CASES = ["pt5", "ted", "aula"]
HERE = Path(__file__).resolve().parent


def read(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def check(rows, reference, count):
    refs = {r["audio_sha256"]: r for r in reference if r["variant"] == "q4"}
    assert len(rows) == count * len(CASES) * len(MODES)
    assert len({r["audio_sha256"] for r in rows}) == len(CASES)
    for case in CASES:
        group = [r for r in rows if r["case"] == case]
        assert len({r["audio_sha256"] for r in group}) == 1
        assert len({r["batches"] for r in group}) == 1
        for mode in MODES:
            subset = [r for r in group if r["mode"] == mode]
            assert sorted(r["trial"] for r in subset) == list(range(1, count + 1))
            for row in subset:
                ref = refs[row["audio_sha256"]]
                for key in ("audio_s", "text_sha256", "segments_sha256"):
                    assert row[key] == ref[key]
                assert row["batches"] > 1 and row["wall_s"] > 0
                assert math.isclose(row["rtfx"] * row["wall_s"], row["audio_s"])
                mem = row["mac_cli"] if mode.startswith("mac") else row["mac_worker"]
                assert mem["samples"] > 0 and mem["tree_peak_bytes"] > 0
                if not mode.startswith("mac"):
                    assert row["guest_max_rss_kib"] > 0
                    assert row["layer"] == ("Fibers" if mode == "fibers" else "Threads")
                    assert row["fiber_forks"] == (
                        row["batches"] - 1 if mode == "fibers" else 0
                    )


def summarize(rows):
    for case in CASES:
        times = {}
        for mode in MODES:
            subset = [r for r in rows if r["case"] == case and r["mode"] == mode]
            if not subset:
                continue

            def median(key, subset=subset):
                return stats.median(r[key] for r in subset)

            memory = [r.get("mac_cli") or r["mac_worker"] for r in subset]
            wall = [r["wall_s"] for r in subset]
            times[mode] = wall
            footprint = stats.median(r["tree_peak_bytes"] for r in memory) / 2**20
            cpu = stats.median(r["cpu_s"] for r in memory)
            extra = (
                "— | —"
                if mode.startswith("mac")
                else f"{median('guest_max_rss_kib') / 1024:.1f} | {median('guest_cpu_s'):.3f}"
            )
            print(
                f"| {case} | {mode} | {stats.median(wall):.3f} | {min(wall):.2f}–{max(wall):.2f} | {median('rtfx'):.1f}× | {median('load_s'):.3f} | {median('encoder_s'):.3f} | {median('decoder_s'):.3f} | {footprint:.1f} | {cpu:.3f} | {extra} |"
            )
        for a, b in [
            ("threads", "fibers"),
            ("serial", "fibers"),
            ("mac-serial", "mac-task"),
            ("mac-base", "mac-task"),
        ]:
            if a in times and b in times:
                delta = stats.median(times[b]) / stats.median(times[a]) - 1
                wins = sum(y < x for x, y in zip(times[a], times[b], strict=True))
                print(case, a, b, f"{delta:+.2%}", wins, file=sys.stderr)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE
    data = read(folder / "results.jsonl")
    check(data, read(HERE.parent / "ultra-v2.jsonl"), 4)
    cuts = read(folder / "cuts.jsonl")
    assert sorted(r["case"] for r in cuts) == sorted(CASES)
    for result in cuts:
        subset = [r for r in data if r["case"] == result["case"]]
        assert all(r["audio_sha256"] == result["audio_sha256"] for r in subset)
        assert all(r["batches"] == result["prefetches"] + 1 for r in subset)
        assert len(result["samples_ns"]) == 100 and min(result["samples_ns"]) > 0
        assert stats.median(result["samples_ns"]) / 1e6 == result["median_ms"]
    summarize(data)
