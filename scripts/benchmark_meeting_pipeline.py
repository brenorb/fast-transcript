#!/usr/bin/env python3
"""Compare real meeting pipelines on complete public utterances, without devices."""
from __future__ import annotations

import argparse
import array
from collections import defaultdict
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import random
import selectors
import subprocess
import sys
import time
import wave

ROOT = Path(__file__).resolve().parents[1]
if not __package__:
    sys.path.insert(0, str(ROOT))
from scripts.benchmark_transcription_engines import edit_distance, normalize
from scripts.test_live_speakers import run as run_speaker_requests
from scripts.meeting_observer import MeetingObserver

RATE = 16000
CASES = ("alternating", "echo", "overlap", "pauses", "long")
EXTRA_CASES = ("three-voices", "noisy-overlap")
JFK_TEXT = "And so, my fellow Americans, ask not what your country can do for you. Ask what you can do for your country."


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read_pcm(path, expected):
    if digest(path) != expected:
        raise ValueError(f"Audio checksum differs: {path}")
    with wave.open(str(path)) as audio:
        if (audio.getframerate(), audio.getnchannels(), audio.getsampwidth()) != (RATE, 1, 2):
            raise ValueError("Baseline sources must be 16-kHz mono PCM16")
        samples = array.array("h", audio.readframes(audio.getnframes()))
    if sys.byteorder != "little":
        samples.byteswap()
    return samples


def sources(*, third_voice=False):
    reference = ROOT / "experiments/transcription_benchmarks/datasets/unified-v2/pt-15s.json"
    if digest(reference) != "3b2b64d39a1d7daff3b60c602b2cdf2506078bf597c5719d8880cbf0f4c16a75":
        raise ValueError("Portuguese reference checksum differs")
    pt = json.loads(reference.read_text())
    entries = [
        ("pt", ROOT / "experiments/transcription_benchmarks/audio/audio_15s_16k_mono.wav",
         "1c60dacdd6d4e9d430e5f0e93e9e5d0f3eb20611ce2535588897e9db3bdfef95",
         pt["utterances"][0]["text"], "original 37-word human benchmark reference"),
        ("jfk", ROOT / "tests/fixtures/jfk.wav",
         "59dfb9a4acb36fe2a2affc14bacbee2920ff435cb13cc314a08c13f66ba7860e",
         JFK_TEXT, "public-domain speech; transcribe-rs 0.3.8 tests/parakeet.rs expected transcript"),
    ]
    if third_voice:
        manifest = ROOT / "experiments/transcription_benchmarks/datasets/librispeech-validation-clean-50/manifest.json"
        if digest(manifest) != "cc73c1c349d941af8cd6db28ab96c5460351978c47937d4b6f14a221101758f3":
            raise ValueError("LibriSpeech human reference checksum differs")
        for index, utterance in enumerate(json.loads(manifest.read_text())["utterances"][:2]):
            if utterance["speaker_id"] != 2277:
                raise ValueError("Expected the same third voice in both held-out utterances")
            entries.append((f"ls-{index}", manifest.parent / utterance["audio_path"],
                            utterance["wav_sha256"], utterance["text"],
                            "LibriSpeech validation-clean human reference, speaker 2277"))
    return {name: dict(pcm=read_pcm(path, sha), text=text, sha256=sha,
                       reference_type=kind, path=str(path.relative_to(ROOT)))
            for name, path, sha, text, kind in entries}


def write_pcm(path, samples):
    samples = array.array("h", samples)
    if sys.byteorder != "little":
        samples.byteswap()
    with wave.open(str(path), "wb") as audio:
        audio.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        audio.writeframes(samples.tobytes())


def prepare_case(directory, kind, voices, long_repeats=6):
    if kind not in (*CASES, *EXTRA_CASES) or long_repeats < 1:
        raise ValueError("Unknown case or nonpositive repeat count")
    directory.mkdir(parents=True, exist_ok=False)
    turns, position = [], 0
    overlap = kind in ("overlap", "noisy-overlap")
    gap = 4 * RATE if kind == "pauses" else RATE
    repeats = long_repeats if kind == "long" else 1
    sequence = ("pt", "jfk", "ls-0", "pt", "ls-1", "jfk") if kind == "three-voices" else ("pt", "jfk", "pt", "jfk")
    for _ in range(repeats):
        for key in sequence:
            count = len(voices[key]["pcm"])
            speaker = "librispeech-2277" if key.startswith("ls-") else key
            turns.append(dict(speaker=speaker, audio_key=key, source="microphone" if key == "pt" else "system",
                              start_frame=position, end_frame=position + count,
                              text=voices[key]["text"]))
            position += count + (-2 * RATE if overlap else gap)
    frames = max(turn["end_frame"] for turn in turns) + RATE
    tracks = {source: array.array("h", [0]) * frames for source in ("microphone", "system")}
    for turn in turns:
        tracks[turn["source"]][turn["start_frame"]:turn["end_frame"]] = voices[turn["audio_key"]]["pcm"]
    if kind == "echo":
        for index, sample in enumerate(tracks["system"][:-2400]):
            at = index + 2400
            tracks["microphone"][at] = max(-32768, min(32767, tracks["microphone"][at] + round(sample * 0.35)))
    if kind == "noisy-overlap":
        rng = random.Random(8128)
        # Independent stationary noise per track at 12 dB signal/noise RMS,
        # including the silent portions of each track in the signal power.
        for samples in tracks.values():
            sigma = math.sqrt(sum(s*s for s in samples) / frames) / (10 ** (12/20))
            for index, sample in enumerate(samples):
                samples[index] = max(-32768, min(32767, sample + round(rng.gauss(0, sigma))))
    for source, samples in tracks.items():
        write_pcm(directory / f"{source}.wav", samples)
    reference = dict(case=kind, sample_rate=RATE, frames=frames, overlapping=overlap,
                     turns=turns, sources={key: {k: v for k, v in value.items() if k != "pcm"}
                                           for key, value in voices.items()})
    (directory / "reference.json").write_text(json.dumps(reference, ensure_ascii=False, indent=2) + "\n")
    return reference


def speaker_word_errors(turns, segments):
    """Permutation-minimized speaker-concatenated word errors, with empty padding."""
    reference, hypothesis = defaultdict(list), defaultdict(list)
    for turn in turns:
        reference[turn["speaker"]].extend(normalize(turn["text"]).split())
    for segment in segments:
        hypothesis[segment.get("speaker")].extend(normalize(segment["text"]).split())
    left, right = list(reference.values()), list(hypothesis.values())
    width = max(len(left), len(right))
    if width > 12:
        raise ValueError("Benchmark supports at most twelve speaker clusters")
    if not sum(map(len, left)):
        raise ValueError("A nonempty reference is required")
    left += [[] for _ in range(width - len(left))]
    right += [[] for _ in range(width - len(right))]
    costs = [[edit_distance(a, b) for b in right] for a in left]
    totals = {0: 0}
    for row in range(width):
        following = {}
        for used, total in totals.items():
            for column in range(width):
                if used & (1 << column):
                    continue
                key = used | (1 << column)
                following[key] = min(following.get(key, math.inf), total + costs[row][column])
        totals = following
    return totals[(1 << width) - 1]


def score(reference, result):
    view = result.get("conversation") or result
    segments = view.get("segments") or []
    words = normalize(" ".join(t["text"] for t in reference["turns"])).split()
    hypothesis = normalize(view["text"]).split()
    cluster_edits = speaker_word_errors(reference["turns"], segments)
    labeled = sum(len(normalize(s["text"]).split()) for s in segments if s.get("speaker") is not None)
    emitted = sum(len(normalize(s["text"]).split()) for s in segments)
    return dict(reference_words=len(words),
                word_errors=None if reference["overlapping"] else edit_distance(words, hypothesis),
                wer=None if reference["overlapping"] else edit_distance(words, hypothesis) / len(words),
                speaker_word_errors=cluster_edits, cpwer=cluster_edits / len(words),
                labeled_word_fraction=labeled / emitted if emitted else 0.,
                hypothesis_speakers=len({s["speaker"] for s in segments if s.get("speaker") is not None}))


def percentile(values, fraction):
    if not values:
        return None
    values = sorted(values)
    at = (len(values) - 1) * fraction
    low = int(at)
    return values[low] + (values[math.ceil(at)] - values[low]) * (at - low)


def require_speaker_cache(directory):
    model = directory / "ls-eend/dih3/optimized/dih3/500ms/ls_eend_dih3_500ms.mlmodelc"
    for name in ("coremldata.bin", "model.mil", "metadata.json", "weights/weight.bin"):
        if not (model / name).is_file() or (model / name).stat().st_size == 0:
            raise ValueError(f"Pre-cache the pinned speaker model before timing: {model / name}")

    for name in ("Embedding", "FBank", "Segmentation", "PldaRho"):
        asset = directory / "speaker-diarization" / (name + ".mlmodelc") / "coremldata.bin"
        if not asset.is_file() or not asset.stat().st_size:
            raise ValueError(f"Pre-cache the speaker model before timing: {asset}")


def measure_speaker_work(binary, models, directory):
    sessions = [p for p in (directory / "sessions").iterdir() if p.is_dir()]
    if len(sessions) != 1:
        raise ValueError("Expected exactly one retained benchmark session")
    prepared = time.monotonic()
    data = (sessions[0] / "system.pcm").read_bytes()
    hashes = {"system.pcm": hashlib.sha256(data).hexdigest()}
    samples = array.array("h", data)
    if sys.byteorder != "little":
        samples.byteswap()
    system = [sample / 32768. for sample in samples]
    preparation_seconds = time.monotonic() - prepared
    measured = run_speaker_requests(binary, models, system, RATE, require_two_by_20s=False)
    (directory / "speaker-request-seconds.json").write_text(json.dumps(measured["audio_request_seconds"]) + "\n")
    return dict(device="local Core ML (SDK defaults)",
                scope="Isolated worker on exact retained system PCM; request JSON encoding and sample conversion excluded from request timers; no concurrent ASR",
                preparation_seconds=preparation_seconds, source_pcm_sha256=hashes,
                **{k: v for k, v in measured.items() if k not in ("final", "before_finish", "audio_request_seconds")})


def finish_speaker_measurements(output, binary, models):
    require_speaker_cache(models)
    report_path = output / "report.json"
    report = json.loads(report_path.read_text())
    report.update(complete=False, asr_complete=True, speaker_binary_sha256=digest(binary))
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    for metrics in report["runs"]:
        if "isolated_speaker_work" not in metrics:
            directory = output / f"{metrics['case']}-{metrics['repetition']}"
            metrics["isolated_speaker_work"] = measure_speaker_work(binary, models, directory)
            (directory / "metrics.json").write_text(json.dumps(metrics, ensure_ascii=False, indent=2) + "\n")
            report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    report["complete"] = True
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    return report


def run_case(binary, directory, reference, model, speaker_models=None, extra_environment=None):
    environment = {k: v for k, v in os.environ.items() if not k.startswith("FSCRIPT_")}
    environment.update(extra_environment or {})
    environment.update(FSCRIPT_CAPTURE_TEST_WAV=str(directory / "microphone.wav"),
                       FSCRIPT_SYSTEM_CAPTURE_TEST_WAV=str(directory / "system.wav"),
                       FSCRIPT_CONFIG_FILE=str(directory / "config.json"),
                       FSCRIPT_CALENDAR_CONFIG_FILE=str(directory / "calendar.json"),
                       FSCRIPT_MEETING_CONFIG_FILE=str(directory / "meeting.json"),
                       FSCRIPT_INFERENCE_TRACE=str(directory / "inference.jsonl"),
                       UV_OFFLINE="1", HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1")
    if speaker_models:
        environment["FSCRIPT_MEETING_SPEAKERS_MODEL_DIR"] = str(speaker_models)
    command = [str(binary), "meeting", "--control", "--json", "--model", model,
               "--output-dir", str(directory / "sessions")]
    observations, update_ages, update_gaps = [], [], []
    completed = None
    first_text = first_speakers = model_ready = capture_start = stop_sent = None
    previous_text, previous_end, previous_visible = "", 0., None
    observer = MeetingObserver()
    started = time.monotonic()
    duration = reference["frames"] / RATE
    with (directory / "stderr.log").open("wb") as diagnostics, (directory / "events.jsonl").open("wb") as events:
        process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=diagnostics, env=environment, bufsize=0)
        try:
            process.stdin.write(b'{"action":"start"}\n'); process.stdin.flush()
            deadline = started + duration + 180
            with selectors.DefaultSelector() as selector:
                selector.register(process.stdout, selectors.EVENT_READ)
                pending = bytearray()
                while True:
                    now = time.monotonic()
                    if now >= deadline:
                        raise TimeoutError(f"Meeting benchmark exceeded its deadline: {directory}")
                    if capture_start is not None and stop_sent is None and now - capture_start >= duration:
                        process.stdin.write(b'{"action":"stop"}\n'); process.stdin.flush()
                        stop_sent = time.monotonic()
                    wait = min(1., max(0., capture_start + duration - now)) if capture_start is not None and stop_sent is None else 1.
                    if not selector.select(wait):
                        if process.poll() is not None:
                            break
                        continue
                    chunk = os.read(process.stdout.fileno(), 65536)
                    if not chunk:
                        if pending:
                            raise ValueError("Meeting ended with an incomplete JSONL event")
                        break
                    pending.extend(chunk)
                    if len(pending) > 16 * 1024 * 1024:
                        raise ValueError("Meeting event exceeds the benchmark reader bound")
                    while True:
                        ending = pending.find(b"\n")
                        if ending < 0:
                            break
                        line = bytes(pending[:ending + 1])
                        del pending[:ending + 1]
                        observed = time.monotonic()
                        event = json.loads(line)
                        events.write(line)
                        metadata = dict(at_s=observed - started, bytes=len(line), type=event["type"])
                        observations.append(metadata)
                        if event["type"] == "completed":
                            completed = dict(at_s=metadata["at_s"], result=event["data"]["result"])
                        data = observer.consume(event)["data"]
                        if event["type"] == "started":
                            capture_start = observed
                        if event["type"] == "model_ready":
                            model_ready = observed - started
                        if event["type"] == "update":
                            view = data.get("conversation") or data
                            text, segments = view.get("text", ""), view.get("segments") or []
                            if text.strip() and first_text is None:
                                first_text = observed - started
                            if len({s.get("speaker") for s in segments} - {None}) >= 2 and first_speakers is None:
                                first_speakers = observed - started
                            latest = max((s["end_s"] for s in segments), default=0.)
                            if text.strip() and text != previous_text:
                                if previous_visible is not None:
                                    update_gaps.append(observed - previous_visible)
                                if previous_visible is not None and capture_start is not None and latest > previous_end and stop_sent is None:
                                    update_ages.append(max(0., observed - capture_start - latest))
                                previous_visible, previous_text = observed, text
                                previous_end = max(previous_end, latest)
                code = process.wait(timeout=15)
            if code:
                raise RuntimeError((directory / "stderr.log").read_text()[-6000:])
        finally:
            if process.poll() is None:
                try:
                    process.stdin.write(b'{"action":"cancel"}\n'); process.stdin.flush()
                    process.communicate(timeout=10)
                except (BrokenPipeError, subprocess.TimeoutExpired):
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill(); process.wait(timeout=5)
            for stream in (process.stdin, process.stdout):
                stream.close()
    if completed is None or first_text is None or stop_sent is None:
        raise ValueError(f"Incomplete benchmark lifecycle: {directory}")
    result = completed["result"]
    calls = [json.loads(line) for line in (directory / "inference.jsonl").read_text().splitlines()]
    if not calls or any(not call["succeeded"] for call in calls):
        raise ValueError("Baseline requires complete successful inference accounting")
    (directory / "observations.json").write_text(json.dumps(
        observations, indent=2) + "\n")
    metrics = dict(case=reference["case"], reference_audio_seconds=duration,
                   captured_audio_seconds=result["audio_seconds"], model=result.get("model"),
                   cold_process_to_first_text_s=first_text, model_ready_observed_s=model_ready,
                   reported_asr_load_s=result["load_seconds"],
                   first_text_after_capture_s=first_text - (capture_start - started),
                   first_two_speakers_s=first_speakers,
                   stop_to_completed_s=completed["at_s"] - (stop_sent - started),
                   warm_asr_call_p50_s=percentile([r["elapsed_seconds"] for r in calls[1:]], .5),
                   warm_asr_call_p95_s=percentile([r["elapsed_seconds"] for r in calls[1:]], .95),
                   visible_update_gap_p95_s=percentile(update_gaps, .95),
                   warm_latest_text_age_p95_s=percentile(update_ages, .95),
                   update_age_observations=len(update_ages),
                   asr_calls=len(calls), asr_input_seconds=sum(r["input_frames"] / r["sample_rate"] for r in calls),
                   asr_wall_s=sum(r["elapsed_seconds"] for r in calls),
                   update_events=sum(o["type"] == "update" for o in observations),
                   update_bytes=sum(o["bytes"] for o in observations if o["type"] == "update"),
                   **score(reference, result))
    (directory / "metrics.json").write_text(json.dumps(metrics, ensure_ascii=False, indent=2) + "\n")
    return metrics


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--model", default="parakeet-ultra")
    parser.add_argument("--buffer-meetings", action="store_true")
    parser.add_argument("--fast-draft", action="store_true")
    parser.add_argument("--pipeline", choices=("legacy", "canonical"), default="canonical")
    parser.add_argument("--speaker-model-dir", type=Path)
    parser.add_argument("--case", choices=(*CASES, *EXTRA_CASES), action="append")
    parser.add_argument("--long-repeats", type=int, default=6)
    parser.add_argument("--repetitions", type=int, default=1)
    args = parser.parse_args()
    if args.long_repeats < 1 or args.repetitions < 1:
        parser.error("Repeat counts must be positive")
    output = args.output_dir.absolute()
    output.mkdir(parents=True, exist_ok=False)
    binary = args.binary.absolute()
    speaker_models = args.speaker_model_dir.absolute() if args.speaker_model_dir else Path.home() / "Library/Application Support/fast-transcript/speakers"
    require_speaker_cache(speaker_models)
    voices = sources(third_voice="three-voices" in (args.case or ()))
    report = dict(protocol="meeting-pipeline-baseline-v1", pipeline=args.pipeline, fast_draft=args.fast_draft,
                  buffer_meetings=args.buffer_meetings, binary=str(binary), binary_sha256=digest(binary),
                  machine=subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip(),
                  architecture=platform.machine(), macos=platform.mac_ver()[0],
                  cache_scope="Fresh processes with existing download caches; filesystem cache uncontrolled; no build/download in timings",
                  capture_scope="Explicit paced public WAV transports; no capture devices",
                  warm_scope="Calls after the first in the same loaded speech engine; no process reload",
                  update_age_scope="Receipt time since started minus advancing latest cue end, after first visible text and before stop; coarse-cue proxy, not word emission latency",
                  work_scope="Every shared ASR call, including repeated and overlapping input; excludes speaker-model compute",
                  overlap_scoring="Global WER undefined for simultaneous speakers; cpWER and labeled coverage reported",
                  complete=False, runs=[])
    (output / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    for repetition in range(args.repetitions):
        for kind in args.case or CASES:
            directory = output / f"{kind}-{repetition + 1}"
            reference = prepare_case(directory, kind, voices, args.long_repeats)
            print(f"Running {directory.name}: {reference['frames'] / RATE:.1f}s", flush=True)
            metrics = run_case(binary, directory, reference, args.model, speaker_models,
                               extra_environment={"FSCRIPT_MEETING_PIPELINE": args.pipeline,
                                                  "FSCRIPT_BUFFER_MEETINGS": str(int(args.buffer_meetings)),
                                                  "FSCRIPT_FAST_DRAFT": str(int(args.fast_draft))})
            metrics["repetition"] = repetition + 1
            report["runs"].append(metrics)
            (output / "report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
            print(json.dumps(metrics, ensure_ascii=False), flush=True)
    finish_speaker_measurements(output, binary.resolve().parent / "FastTranscriptSpeakers", speaker_models)


if __name__ == "__main__":
    main()
