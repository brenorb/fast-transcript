#!/usr/bin/env python3
"""Measure first and retained-engine dictation from paced public WAV input."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import wave

ROOT = Path(__file__).resolve().parents[1]


def measure(binary, model, mode, source, repetitions):
    with wave.open(str(source)) as wav:
        duration = wav.getnframes() / wav.getframerate()
    environment = {k: v for k, v in os.environ.items() if not k.startswith("FSCRIPT_")}
    environment.update(FSCRIPT_CAPTURE_TEST_WAV=str(source.resolve()), UV_OFFLINE="1",
                       HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1")
    with tempfile.TemporaryDirectory() as directory:
        command = [str(binary), "record", "--control", "--model", model, mode,
                   "--output-dir", directory, "--quiet"]
        with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=environment) as process:
            def event(kind):
                line = process.stdout.readline()
                if not line:
                    raise RuntimeError(f"Worker exited before {kind}")
                reply = json.loads(line)
                if reply["type"] != kind:
                    raise RuntimeError(reply)
                return reply["data"]

            def send(action):
                process.stdin.write((json.dumps({"action": action}) + "\n").encode())
                process.stdin.flush()

            try:
                event("ready")
                for index in range(repetitions):
                    send("start")
                    event("recording")
                    time.sleep(duration + 0.15)
                    release = time.monotonic()
                    send("stop")
                    event("processing")
                    data = event("completed")
                    elapsed = time.monotonic() - release
                    result = data["result"]
                    yield dict(mode=mode, model=result["model"], clip=index + 1,
                               warm=data["model_reused"], duration=result["audio_seconds"],
                               recognition_s=result["transcribe_seconds"], load_s=result["load_seconds"],
                               release_to_saved_result_s=elapsed,
                               text_sha256=hashlib.sha256(result["text"].encode()).hexdigest())
            finally:
                if process.poll() is None:
                    send("shutdown")
                    try:
                        process.wait(timeout=10)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--model", default="parakeet-v3-int8")
    parser.add_argument("--repetitions", type=int, default=3)
    parser.add_argument("--source", type=Path, default=ROOT / "tests/fixtures/jfk.wav")
    args = parser.parse_args()
    if args.repetitions < 2:
        parser.error("Use at least two clips to measure model reuse")
    hashes = set()
    for mode in ("--defer-model", "--warm-on-start"):
        for row in measure(args.binary.resolve(), args.model, mode, args.source, args.repetitions):
            print(json.dumps(row), flush=True)
            hashes.add(row["text_sha256"])
    if len(hashes) != 1:
        raise RuntimeError("Text differed between runs")


if __name__ == "__main__":
    main()
