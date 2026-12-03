"""Accounting independently observes every request in the one meeting schedule."""
import json
import subprocess

import pytest

from tests import test_meeting_cli as meeting
from tests import test_meeting_speakers_cli as speakers


@pytest.fixture
def session():
    meeting.MeetingCLI.setUpClass()
    case = meeting.MeetingCLI()
    case.setUp()
    case.env.pop("FSCRIPT_INFERENCE_TRACE", None)
    worker = case.root / "speakers"
    worker.write_text(speakers.WORKER)
    worker.chmod(0o755)
    case.env.update(FSCRIPT_MEETING_SPEAKERS_BINARY=str(worker),
                    SPEAKER_PROCESS_LOG=str(case.root / "speaker-pids"),
                    SPEAKER_AUDIO_LOG=str(case.root / "speaker-audio"))
    model = case.root / "worker"
    source = model.read_text()
    original = "        seconds = audio.getnframes() / audio.getframerate()"
    assert source.count(original) == 1
    model.write_text(source.replace(original, original + '\n        with open(os.environ["ACCOUNTING_MODEL_INPUTS"], "a") as log: log.write(str(audio.getnframes()) + "\\n")'))
    case.env["ACCOUNTING_MODEL_INPUTS"] = str(case.root / "model-inputs")
    try:
        yield case
    finally:
        case.doCleanups()


def complete(case):
    process = case.spawn("--duration", 3)
    events = case.through(process, "completed")
    assert process.wait(timeout=5) == 0, process.stderr.read().decode()
    return events[-1]["data"]


def test_trace_matches_independently_observed_model_audio_and_schedule_work(session):
    trace = session.root / "accounting.jsonl"
    session.env["FSCRIPT_INFERENCE_TRACE"] = str(trace)
    result = complete(session)["result"]
    records = [json.loads(line) for line in trace.read_text().splitlines()]
    actual_frames = [int(line) for line in (session.root / "model-inputs").read_text().splitlines()]
    assert [record["input_frames"] for record in records] == actual_frames
    # Every successful schedule call is now represented in the final work list.
    assert len(records) == len(result["chunks"])
    assert sum(record["input_frames"] for record in records) == sum(round(c["audio_seconds"] * 16000) for c in result["chunks"])
    assert sum(record["elapsed_seconds"] for record in records) == pytest.approx(result["transcribe_seconds"])
    assert len({record["process_id"] for record in records}) == 1
    for record in records:
        assert set(record) == {"version", "process_id", "input_frames", "sample_rate", "elapsed_seconds", "succeeded"}
        assert record["version"] == 1 and record["sample_rate"] == 16000
        assert record["succeeded"] and record["elapsed_seconds"] >= 0


def test_failed_engine_call_is_counted_and_capture_still_finishes(session):
    trace = session.root / "accounting.jsonl"
    session.env.update(FSCRIPT_INFERENCE_TRACE=str(trace), MEETING_INFERENCE_FAIL="1")
    process = session.spawn("--duration", 3)
    events = session.finish(process, status=1)
    assert any(event["type"] == "recognition_error" for event in events)
    records = [json.loads(line) for line in trace.read_text().splitlines()]
    assert len(records) == 1 and records[0]["succeeded"] is False
    assert records[0]["input_frames"] > 0
    saved = next(event["data"] for event in events if event["type"] == "saved")
    assert all(frames >= 2.9 * 16000 for frames in saved["manifest"]["track_frames"])


def test_explicit_unwritable_trace_is_an_error_instead_of_missing_measurements(session):
    session.env["FSCRIPT_INFERENCE_TRACE"] = str(session.root)
    process = session.spawn("--duration", 3)
    events = session.finish(process, status=1)
    assert any(event["type"] == "recognition_error" and "inference accounting trace" in str(event["data"]) for event in events)
    assert any(event["type"] == "saved" for event in events)


def test_accounting_does_not_change_saved_audio_recognition(session):
    saved = complete(session)
    command = [str(meeting.fixture.BINARY), "meeting", "transcribe", saved["directory"], "--model", "ultra", "--json"]
    outputs = []
    for enabled in (False, True):
        environment = dict(session.env)
        if enabled:
            environment["FSCRIPT_INFERENCE_TRACE"] = str(session.root / "replay-accounting.jsonl")
        run = subprocess.run(command, env=environment, capture_output=True, text=True, timeout=15)
        assert run.returncode == 0, run.stderr
        outputs.append(json.loads(run.stdout.splitlines()[-1])["data"]["result"])
    for field in ("text", "segments", "conversation", "audio_seconds", "speaker_diarization"):
        assert outputs[0][field] == outputs[1][field]
