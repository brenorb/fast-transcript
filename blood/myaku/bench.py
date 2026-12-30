"""Paired fresh-process Ultra trials. See the experiment notes for setup."""

import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
import time
from pathlib import Path


def sha(data):
    return hashlib.sha256(data).hexdigest()


def wait_for(path, child):
    deadline = time.monotonic() + 60
    while not path.exists():
        if child.poll() is not None:
            return False
        if time.monotonic() > deadline:
            raise TimeoutError(path.name)
        time.sleep(0.001)
    return True


def measure(args, mode, audio, root):
    report = root / "memory"
    sampler = [args.lab / "footprint", report]
    if mode.startswith("mac"):
        binary = args.base if mode == "mac-base" else Path("build/fscript")
        env = dict(os.environ, FSCRIPT_PREFETCH_CUTS=str(int(mode == "mac-task")))
        cmd = [
            *sampler,
            binary,
            audio,
            "--model",
            "ultra",
            "--model-dir",
            args.weights,
            "--lanes",
            "8",
            "--json",
            "--quiet",
            "-D",
            "--stdout",
        ]
        start = time.perf_counter()
        doc = subprocess.check_output(cmd, env=env, timeout=90)
        return json.loads(doc), {
            "wall_s": time.perf_counter() - start,
            "mac_cli": json.loads(report.read_text()),
        }

    guest_root = Path("/lab") / root.name
    cmd = [
        "docker",
        "exec",
        args.container,
        "python3",
        "/lab/tools/linux.py",
        guest_root,
        mode,
        Path("/lab") / audio.name,
    ]
    with (
        (root / "result").open("wb") as out,
        (root / "err").open("wb") as err,
        subprocess.Popen(cmd, stdout=out, stderr=err) as guest,
    ):
        try:
            if not wait_for(root / "ready", guest):
                raise RuntimeError((root / "err").read_text())
            worker = [
                *sampler,
                args.uv,
                "run",
                "--quiet",
                "--no-project",
                "--python",
                "3.12",
                "--with",
                "mlx==0.33.0",
                "--with",
                "numpy==2.5.5",
                "--with",
                "tokenizers==0.23.3",
                "--with",
                "huggingface-hub==2.8.0",
                "python",
                "-u",
                "build/ultra_lanes.py",
                "moondream/parakeet-ultra",
                "local",
                args.weights,
                "8",
            ]
            with subprocess.Popen(
                worker, stdin=subprocess.PIPE, stdout=subprocess.PIPE
            ) as gpu:
                i = 0
                try:
                    while True:
                        msg = gpu.stdout.readline()
                        if not msg or "error" in json.loads(msg):
                            raise RuntimeError(msg)
                        temp = root / "response"
                        temp.write_bytes(msg)
                        temp.rename(root / f"{i}.reply")
                        i += 1
                        request = root / f"{i}.request"
                        if not wait_for(request, guest):
                            break
                        data = json.loads(request.read_text())
                        path = (
                            root / Path(data["audio_path"]).relative_to(guest_root)
                        ).resolve()
                        assert path.is_relative_to(root) and path.name == "block.wav"
                        data["audio_path"] = str(path)
                        gpu.stdin.write(json.dumps(data).encode() + b"\n")
                        gpu.stdin.flush()
                finally:
                    gpu.stdin.close()
                assert gpu.wait(timeout=15) == 0
        finally:
            if guest.poll() is None:
                guest.terminate()
    stderr = (root / "err").read_text()
    if guest.returncode:
        raise RuntimeError(stderr)
    header, doc = (root / "result").read_bytes().split(b"\n", 1)
    metrics, doc = json.loads(header), json.loads(doc)
    match = re.search(r"MYAKU TaskLayer\.(\w+) (\d+) 0 0$", stderr, re.MULTILINE)
    if not match:
        raise RuntimeError(stderr)
    layer, forks = match.groups()
    assert layer == ("Fibers" if mode == "fibers" else "Threads"), stderr
    assert int(forks) == (len(doc["chunks"]) - 1 if mode == "fibers" else 0), stderr
    assert i == 1 + len(doc["chunks"])
    return doc, dict(
        **metrics,
        layer=layer,
        fiber_forks=int(forks),
        mac_worker=json.loads(report.read_text()),
    )


def main():
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("lab", type=Path)
    p.add_argument("weights", type=Path)
    p.add_argument("base", type=Path)
    p.add_argument("uv", type=Path)
    p.add_argument("container")
    p.add_argument("--runs", type=int, default=4)
    p.add_argument("--cases", nargs="+", default=["pt5", "ted", "aula"])
    p.add_argument(
        "--modes",
        nargs="+",
        default=["mac-base", "mac-serial", "mac-task", "serial", "threads", "fibers"],
    )
    args = p.parse_args()
    baselines = {
        r["audio_sha256"]: r
        for r in map(json.loads, Path("ultra-v2.jsonl").read_text().splitlines())
        if r["variant"] == "q4"
    }
    for case in args.cases:
        audio = args.lab / (case + ".wav")
        ref = baselines[sha(audio.read_bytes())]
        for n in range(args.runs):
            shift = (n // 2) % len(args.modes)
            order = args.modes[shift:] + args.modes[:shift]
            for mode in order[:: (-1 if n % 2 else 1)]:
                with tempfile.TemporaryDirectory(dir=args.lab) as folder:
                    doc, row = measure(args, mode, audio, Path(folder))
                text = sha(doc["text"].encode())
                segments = sha(json.dumps(doc["segments"], sort_keys=True).encode())
                assert (
                    text == ref["text_sha256"] and segments == ref["segments_sha256"]
                ), (case, mode, text, segments)
                assert doc["audio_seconds"] == ref["audio_s"]
                batches = [c["batch"] for c in doc["chunks"]]
                assert sum(sum(b["lane_steps"]) for b in batches) == ref["steps"]
                row.update(
                    case=case,
                    trial=n + 1,
                    mode=mode,
                    audio_sha256=ref["audio_sha256"],
                    audio_s=ref["audio_s"],
                    text_sha256=text,
                    segments_sha256=segments,
                    batches=len(batches),
                    rtfx=ref["audio_s"] / row["wall_s"],
                    load_s=doc["load_seconds"],
                    encoder_s=sum(b["encoder_seconds"] for b in batches),
                    decoder_s=sum(b["decoder_seconds"] for b in batches),
                )
                print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()
