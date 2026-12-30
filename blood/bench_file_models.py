"""Measure the bundled file engines on the original M1 kit. Run from blood/."""
import argparse
import hashlib
import json
import os
from datetime import datetime, timezone
from pathlib import Path
import subprocess
import tempfile
import time
import wave

from bench_lanes import verify, words
from score import word_edits

SUITE = Path("../experiments/transcription_benchmarks/datasets/unified-v2")
HASHES = {
    "cozinha-de-pedra": "b1b0ca44f17091d0ab7923ee863d21e7ecbe7a65f739bdada31c116ca30b04e1",
    "pt-5min": "678582d568aade93a7a6b3803a89759aa8c124380d2c9dc961bb2e3c2e040ba1",
    "ted": "2b510d92115690e04c3b6871bec34f525346cf35577e03f4b302989e38c17131",
}
CASES = [
    ("cozinha-de-pedra", "tinyasr-pt", True),
    ("ted", "whisper-base.en", False),
    ("ted", "tinyasr-en", False),
    ("pt-5min", "tinyasr-pt", True),
    ("cozinha-de-pedra", "tinyasr-pt", False),
    ("ted", "whisper-small.en", False),
    ("ted", "tinyasr-en", True),
    ("pt-5min", "tinyasr-pt", False),
]


def command(*args):
    return subprocess.check_output(args, text=True).strip()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def lecture_reference(audio_sha256, duration):
    path = Path(__file__).resolve().parents[1] / (
        "experiments/transcription_benchmarks/references/cozinha-de-pedra-v1.json"
    )
    ref = json.loads(path.read_text())
    text = " ".join(u["text"] for u in ref["utterances"])
    tokens = words(text)
    if (ref["audio_sha256"] != audio_sha256 or ref["audio_seconds"] != duration
            or digest(text.encode()) != ref["text_sha256"] or len(tokens) != ref["reference_words"]
            or ref["reference_type"] != "mixed-human-estimated"):
        raise ValueError("lecture audio or reference mismatch")
    return tokens, ref["text_sha256"]


def recording(kit, name):
    wav = kit / (name + ".wav")
    if digest(wav.read_bytes()) != HASHES[name]:
        raise ValueError(f"unexpected WAV: {name}")
    with wave.open(str(wav)) as f:
        duration = f.getnframes() / f.getframerate()
    reference = None
    if name != "cozinha-de-pedra":
        manifest = "en-ted-ken-robinson" if name == "ted" else name
        case = json.loads((SUITE / (manifest + ".json")).read_text())
        verify(wav, case)
        reference = words(" ".join(u["text"] for u in case["utterances"]))
        assert len(reference) == case["reference_words"]
    return wav, duration, reference


def measure(cli, env, recordings, output, case, trial):
    name, model, stream = case
    wav, duration, reference = recordings[name]
    args = [cli] + (["--stream"] if stream else [])
    args += ["--model", model, "--json", "--output", output, "--", wav]
    source = command("pmset", "-g", "batt").splitlines()[0].split("'")[1]
    started = datetime.now(timezone.utc).isoformat(timespec="seconds")
    start = time.perf_counter()
    run = subprocess.run(args, env=env, stdout=subprocess.PIPE, check=True, timeout=600)
    elapsed = time.perf_counter() - start
    doc = json.loads(output.read_text())
    if stream:
        event = json.loads(run.stdout.splitlines()[-1])
        assert event["type"] == "completed" and event["data"]["result"]["text"] == doc["text"]
    assert doc["model"]["name"] == model
    assert abs(doc["audio_seconds"] - duration) < 1 / 16000
    assert doc["chunks"][0]["start_s"] == 0
    assert abs(doc["chunks"][-1]["end_s"] - duration) < 1 / 16000
    assert doc["text"] and doc["segments"]
    hyp = words(doc["text"])
    metrics = {}
    if name == "cozinha-de-pedra":
        reference, ref_hash = lecture_reference(HASHES[name], duration)
        metrics = word_edits(reference, hyp)
        metrics.update(reference_words=len(reference), reference_text_sha256=ref_hash,
                       reference_type="mixed-human-estimated",
                       estimated_wer=metrics["errors"] / len(reference))
    elif reference:
        metrics = word_edits(reference, hyp)
        metrics.update(reference_words=len(reference), wer=metrics["errors"] / len(reference))
    return dict(
        started_utc=started, power=source, trial=trial, case=name, model=model,
        runtime=doc["model"]["runtime"], stream=stream, audio_sha256=HASHES[name],
        audio_s=duration, wall_s=elapsed, rtfx=duration / elapsed,
        chunk_count=len(doc["chunks"]), last_chunk_s=doc["chunks"][-1]["end_s"],
        last_speech_s=doc["segments"][-1]["end_s"], words=len(hyp),
        text_sha256=digest(doc["text"].encode()),
        segments_sha256=digest(json.dumps(doc["segments"], sort_keys=True).encode()),
        **metrics,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kit", type=Path)
    parser.add_argument("--build-commit", required=True, help="revision used to build the app")
    parser.add_argument("--cli", type=Path, default=Path(
        "../target/desktop/Fast Transcript Blood.app/Contents/Helpers/fscript"))
    args = parser.parse_args()
    cli = args.cli.resolve()
    recordings = {name: recording(args.kit.resolve(), name) for name in HASHES}
    meta = dict(
        commit=command("git", "rev-parse", "--verify", args.build_commit + "^{commit}"),
        checkout=command("git", "rev-parse", "HEAD"),
        device=command("sysctl", "-n", "machdep.cpu.brand_string"),
        macos=command("sw_vers", "-productVersion"),
        runner_sha256=digest(Path(__file__).read_bytes()), cli_sha256=digest(cli.read_bytes()),
    )
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, FSCRIPT_CONFIG_FILE=tmp + "/model.json")
        env.pop("FSCRIPT_MODEL_DIR", None)
        for model in sorted({m for _, m, _ in CASES}):
            subprocess.run([cli, "--model", model, "--json", "--stdout", "--",
                            "../tests/fixtures/jfk.wav"], env=env, check=True, stdout=subprocess.DEVNULL)
        for trial, shift in enumerate((0, 3, 6), 1):
            for case in CASES[shift:] + CASES[:shift]:
                path = Path(tmp) / f"{trial}-{case[0]}-{case[1]}-{case[2]}.json"
                result = measure(cli, env, recordings, path, case, trial)
                print(json.dumps({**meta, **result}), flush=True)


if __name__ == "__main__":
    main()
