"""Grounded scoring, fixture coverage and real process observation for the baseline."""
from collections import defaultdict
import itertools
import json
from pathlib import Path
import random
import shutil
import wave

import pytest

from scripts import benchmark_meeting_pipeline as benchmark
from tests.test_inference_accounting import session as accounting_session


@pytest.fixture(scope="module")
def voices():
    return benchmark.sources()


@pytest.mark.parametrize("kind", benchmark.CASES)
def test_complete_reference_utterances_and_both_tracks_are_retained(tmp_path, voices, kind):
    root = tmp_path / kind
    reference = benchmark.prepare_case(root, kind, voices, long_repeats=2)
    assert len(reference["turns"]) == (8 if kind == "long" else 4)
    assert {turn["speaker"] for turn in reference["turns"]} == {"pt", "jfk"}
    assert sum(len(benchmark.normalize(t["text"]).split()) for t in reference["turns"]) > 100
    for source in ("microphone", "system"):
        with wave.open(str(root / f"{source}.wav")) as audio:
            assert (audio.getnchannels(), audio.getsampwidth(), audio.getframerate()) == (1, 2, 16000)
            assert audio.getnframes() == reference["frames"]
    for turn in reference["turns"]:
        assert turn["end_frame"] - turn["start_frame"] == len(voices[turn["speaker"]]["pcm"])
        assert turn["text"] == voices[turn["speaker"]]["text"]
    segments = [dict(start_s=t["start_frame"] / 16000, end_s=t["end_frame"] / 16000,
                     speaker="renamed-" + t["speaker"], text=t["text"]) for t in reference["turns"]]
    result = dict(conversation=dict(text=" ".join(t["text"] for t in segments), segments=segments))
    scores = benchmark.score(reference, result)
    assert scores["cpwer"] == 0
    assert scores["labeled_word_fraction"] == 1
    assert scores["hypothesis_speakers"] == 2
    assert scores["wer"] == (None if kind == "overlap" else 0)


def test_wrong_speaker_changes_are_penalized_even_when_words_are_exact():
    turns = [dict(speaker="a", text="hello world"), dict(speaker="b", text="good morning"),
             dict(speaker="a", text="welcome back")]
    correct = [dict(speaker="x", text="hello world"), dict(speaker="y", text="good morning"),
               dict(speaker="x", text="welcome back")]
    assert benchmark.speaker_word_errors(turns, correct) == 0
    wrong = [*correct[:2], dict(speaker="y", text="welcome back")]
    assert benchmark.speaker_word_errors(turns, wrong) > 0
    assert benchmark.speaker_word_errors(turns, []) == 6
    assert benchmark.speaker_word_errors(turns, [*correct, dict(speaker="extra", text="hallucination")]) == 1


def test_three_voices_share_two_capture_sources_without_cutting_held_out_utterances(tmp_path):
    # Construction/scoring is device-free and needs no optional dataset cache.
    # The actual held-out run separately verifies the human manifest/audio hashes.
    voices = benchmark.sources()
    voices.update({'ls-0': dict(voices['jfk'], text='first third-voice utterance'),
                   'ls-1': dict(voices['jfk'], text='returning third-voice utterance')})
    reference = benchmark.prepare_case(tmp_path / 'three', 'three-voices', voices)
    turns = reference['turns']
    assert {t['speaker'] for t in turns} == {'pt', 'jfk', 'librispeech-2277'}
    assert {t['speaker'] for t in turns if t['source'] == 'system'} == {'jfk', 'librispeech-2277'}
    assert [t['audio_key'] for t in turns if t['speaker'] == 'librispeech-2277'] == ['ls-0', 'ls-1']
    for turn in turns:
        assert turn['end_frame'] - turn['start_frame'] == len(voices[turn['audio_key']]['pcm'])
        assert turn['text'] == voices[turn['audio_key']]['text']
    segments = [dict(start_s=t['start_frame'] / 16000, end_s=t['end_frame'] / 16000,
                     speaker='renamed-' + t['speaker'], text=t['text']) for t in turns]
    result = dict(conversation=dict(text=' '.join(s['text'] for s in segments), segments=segments))
    scores = benchmark.score(reference, result)
    assert scores['wer'] == scores['cpwer'] == 0
    assert scores['hypothesis_speakers'] == 3


def brute_force_errors(turns, segments):
    left, right = defaultdict(list), defaultdict(list)
    for t in turns:
        left[t["speaker"]].extend(t["text"].split())
    for t in segments:
        right[t["speaker"]].extend(t["text"].split())
    width = max(len(left), len(right))
    refs = list(left.values()) + [[]] * (width - len(left))
    hyps = list(right.values()) + [[]] * (width - len(right))
    return min(sum(benchmark.edit_distance(refs[i], hyps[j]) for i, j in enumerate(order))
               for order in itertools.permutations(range(width)))


def test_property_assignment_matches_independent_exhaustive_permutations():
    randomizer = random.Random(58124)
    for _ in range(250):
        def utterances(size):
            return [dict(speaker=str(randomizer.randrange(size)),
                         text=" ".join(randomizer.choices(["one", "two", "three", "four"], k=randomizer.randrange(1, 5))))
                    for _ in range(randomizer.randrange(1, 6))]
        turns, segments = utterances(3), utterances(4)
        assert benchmark.speaker_word_errors(turns, segments) == brute_force_errors(turns, segments)
        renamed = [dict(s, speaker="other-" + s["speaker"]) for s in segments]
        assert benchmark.speaker_word_errors(turns, renamed) == benchmark.speaker_word_errors(turns, segments)


def test_unlabeled_words_are_explicit_even_when_single_voice_cpwer_is_zero():
    reference = dict(overlapping=False, turns=[dict(speaker="a", text="hello world")])
    result = dict(text="hello world", segments=[dict(text="hello world", speaker=None)])
    scores = benchmark.score(reference, result)
    assert scores["cpwer"] == 0
    assert scores["labeled_word_fraction"] == 0
    assert scores["hypothesis_speakers"] == 0


def test_percentiles_are_interpolated_and_missing_data_stays_missing():
    assert benchmark.percentile([], .95) is None
    assert benchmark.percentile([4], .95) == 4
    assert benchmark.percentile([1, 2, 3, 4, 5], .5) == 3
    assert benchmark.percentile([1, 2, 3, 4, 5], .95) == pytest.approx(4.8)


@pytest.mark.parametrize("pipeline", ["legacy", "canonical"])
def test_process_observer_records_real_cli_events_and_independent_model_calls(accounting_session, pipeline):
    session = accounting_session
    session.env['FSCRIPT_MEETING_PIPELINE'] = pipeline
    directory = session.root / "benchmark"
    directory.mkdir()
    shutil.copy2(session.fixture.source, directory / "microphone.wav")
    shutil.copy2(session.remote, directory / "system.wav")
    reference = dict(case="process-fixture", frames=3 * 16000, overlapping=False,
                     turns=[dict(speaker="fixture", text="reference words")])
    result = benchmark.run_case(Path(session.command()[0]), directory, reference,
                                "ultra", extra_environment=session.env)
    events = [json.loads(line) for line in (directory / "events.jsonl").read_text().splitlines()]
    assert events[-1]["type"] == "completed"
    updates = [e['data'] for e in events if e['type'] == 'update']
    assert updates
    if pipeline == 'canonical':
        assert all('reading_changes' in data and 'conversation' not in data and 'timeline' not in data for data in updates)
    else:
        assert all('conversation' in data for data in updates)
    assert result["asr_calls"] == len((session.root / "model-inputs").read_text().splitlines())
    assert result["asr_input_seconds"] > 3
    assert result["asr_wall_s"] > 0
    assert result["model_ready_observed_s"] <= result["cold_process_to_first_text_s"]
    assert result["stop_to_completed_s"] >= 0
    assert result["warm_asr_call_p95_s"] is not None
    assert result["update_bytes"] > 0
    assert result["update_events"] == sum(e["type"] == "update" for e in events)

    observations = json.loads((directory / "observations.json").read_text())
    assert observations
    assert all(set(o) == {"at_s", "bytes", "type"} for o in observations)


def test_speaker_work_uses_the_exact_saved_pcm_mixture_and_one_loaded_worker(accounting_session, monkeypatch):
    session = accounting_session
    worker = session.root / "speakers"
    code = worker.read_text().replace("dict(version=1, type='ready')", "dict(version=1, type='ready', input_sample_rate=16000)")
    code = code.replace("    request=json.loads(line)", '    request=json.loads(line)\n    if request["action"]=="audio":\n        with open(os.environ["SPEAKER_MIX_LOG"], "a") as log: log.write(json.dumps(request["samples"][:3])+"\\n")')
    worker.write_text(code)
    for key in ("SPEAKER_PROCESS_LOG", "SPEAKER_AUDIO_LOG"):
        monkeypatch.setenv(key, session.env[key])
    mixed_log = session.root / "mixture"
    monkeypatch.setenv("SPEAKER_MIX_LOG", str(mixed_log))
    directory = session.root / "speaker-measurement"
    saved = directory / "sessions" / "one"
    saved.mkdir(parents=True)
    (saved / "microphone.pcm").write_bytes(bytes.fromhex("010000400080"))
    (saved / "system.pcm").write_bytes(bytes.fromhex("000000000040"))
    measured = benchmark.measure_speaker_work(worker, session.root / "unused-models", directory)
    assert json.loads(mixed_log.read_text()) == [1 / 65536, .25, -.25]
    assert measured["audio_requests"] == 1
    assert measured["processed_input_seconds"] == 3 / 16000
    assert measured["setup_seconds"] >= 0
    assert measured["finalize_request_wall_seconds"] >= 0
    assert measured["warm_mean_request_seconds"] is None
    assert len(Path(session.env["SPEAKER_PROCESS_LOG"]).read_text().splitlines()) == 1


def test_missing_model_cache_cannot_silently_turn_startup_into_a_download(tmp_path):
    with pytest.raises(ValueError, match="Pre-cache"):
        benchmark.require_speaker_cache(tmp_path)
