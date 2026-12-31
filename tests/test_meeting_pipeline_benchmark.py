"""Grounded scoring, fixture coverage and real process observation for the baseline."""
from collections import defaultdict
import itertools
import json
from pathlib import Path
import random
import shutil
import wave
import subprocess
import array

import pytest

from scripts import benchmark_meeting_pipeline as benchmark
from tests.test_inference_accounting import session as accounting_session
from experiments.hex_chunking import benchmark as hex_benchmark
from experiments.hex_chunking import hybrid_benchmark


@pytest.fixture(scope='module')
def hex_oracle(tmp_path_factory):
    return hex_benchmark.build_oracle(tmp_path_factory.mktemp('hex-oracle') / 'oracle')


@pytest.fixture(scope='module')
def hybrid_oracle(tmp_path_factory):
    return hex_benchmark.build_oracle(tmp_path_factory.mktemp('hybrid-oracle') / 'oracle', hybrid=True)


def test_hybrid_detector_changes_only_ceiling_and_preserves_upstream(hybrid_oracle):
    generated = hybrid_oracle.parent / 'oracle-generated/hybrid_chunker.rs'
    original = (hex_benchmark.HERE / 'vendor/hex/src/meeting/transcript/chunker.rs').read_text()
    expected = original.replace('const CHUNK_MAX: usize = RATE * 14;', 'const CHUNK_MAX: usize = RATE * 8;')
    expected = '\n'.join('//' + line[3:] if line.startswith('//!') else line for line in expected.splitlines()) + '\n'
    assert generated.read_text() == expected
    hex_benchmark.verify_upstream()


def test_hybrid_hints_are_causal_batch_invariant_and_have_no_stop_tail(hybrid_oracle, tmp_path):
    randomizer = random.Random(81467)
    for index in range(20):
        samples = array.array('h')
        for _ in range(30):
            level = randomizer.choice((0, 30, 3000, 14000))
            samples.extend(randomizer.randint(-level, level) for _ in range(randomizer.randrange(1000, 16000)))
        pcm = tmp_path / f'{index}.pcm'
        pcm.write_bytes(samples.tobytes())
        expected = hex_benchmark.cuts(hybrid_oracle, pcm, 'system', 320)
        batched = hex_benchmark.cuts(hybrid_oracle, pcm, 'system', 1600)
        assert [h['end_frame'] for h in expected] == [h['end_frame'] for h in batched]
        for hint in expected:
            assert 0 < hint['end_frame'] <= hint['available_at_frame'] <= len(samples)
            prefix = tmp_path / 'prefix.pcm'
            prefix.write_bytes(samples[:hint['available_at_frame']].tobytes())
            assert hint in hex_benchmark.cuts(hybrid_oracle, prefix, 'system')
        assert all(h['available_at_frame'] <= old['available_at_frame'] + 1600
                   for h, old in zip(batched, expected))
    tiny = tmp_path / 'tiny.pcm'
    tiny.write_bytes(array.array('h', [100] * 3000).tobytes())
    assert not hex_benchmark.cuts(hybrid_oracle, tiny, 'system')
    tiny.write_bytes(array.array('h', [0] * (32 * 16000)).tobytes())
    assert not hex_benchmark.cuts(hybrid_oracle, tiny, 'system'), 'hard cuts are not commit hints'


def test_hex_pinned_source_and_causal_boundary_properties(hex_oracle, tmp_path):
    randomizer = random.Random(62318)
    # Piecewise speech/noise/silence, including a final remainder below 300 ms.
    for index in range(20):
        samples = array.array('h')
        for _ in range(20):
            level = randomizer.choice((0, 20, 1200, 12000))
            samples.extend(randomizer.randint(-level, level) for _ in range(randomizer.randrange(500, 16000)))
        pcm = tmp_path / f'{index}.pcm'
        pcm.write_bytes(samples.tobytes())
        reference = hex_benchmark.cuts(hex_oracle, pcm, 'system', 320)
        other = hex_benchmark.cuts(hex_oracle, pcm, 'system', 3200)
        # Caller batching can delay delivery, never change the actual cuts.
        assert [(r['core_start_frame'], r['core_end_frame'], r['input_start_frame']) for r in reference] == [
            (r['core_start_frame'], r['core_end_frame'], r['input_start_frame']) for r in other]
        through = 0
        for cut in reference:
            assert cut['core_start_frame'] == through
            assert 0 <= cut['input_start_frame'] <= through < cut['core_end_frame'] <= cut['available_at_frame'] <= len(samples)
            assert cut['core_end_frame'] - through <= 14 * 16000
            assert through - cut['input_start_frame'] <= 2 * 16000
            through = cut['core_end_frame']
        assert len(samples) - through < 4800
        # Future audio cannot change a decision already emitted by its cursor.
        for cut in reference:
            if cut['final_only']:
                continue
            prefix = tmp_path / 'prefix.pcm'
            prefix.write_bytes(samples[:cut['available_at_frame']].tobytes())
            observed = hex_benchmark.cuts(hex_oracle, prefix, 'system')
            assert cut in observed


def test_hex_plan_retains_every_actual_sample_including_short_stop_tail(hex_oracle, tmp_path):
    for name in ('microphone', 'system'):
        with wave.open(str(tmp_path / f'{name}.wav'), 'wb') as output:
            output.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
            output.writeframes(array.array('h', [100] * 3000).tobytes())
    plan = json.loads(hex_benchmark.make_plan(hex_oracle, tmp_path).read_text())
    for track in plan['tracks'].values():
        assert track['oracle_unemitted_tail_frames'] == 3000
        assert track['cuts'] == [dict(core_start_frame=0, core_end_frame=3000,
                                     input_start_frame=0, available_at_frame=3000, final_only=True)]


def test_hex_upstream_pause_properties_run_without_app_dependencies(tmp_path):
    binary = tmp_path / 'upstream-tests'
    subprocess.run(['rustc', '--edition', '2024', '--test', str(hex_benchmark.HERE / 'oracle.rs'),
                    '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)


def test_hex_adoption_rejects_work_savings_with_worse_quality_or_freshness():
    control = dict(case='alternating', repetition=1, arm='control', word_errors=6,
                   speaker_word_errors=6, labeled_word_fraction=1., hypothesis_speakers=2,
                   cold_process_to_first_text_s=5., first_two_speakers_s=18.,
                   warm_latest_text_age_p95_s=2., stop_to_completed_s=.5,
                   asr_calls=50, asr_input_seconds=200., reference_sha256='same',
                   plan_sha256='same', model={'name': 'same'})
    candidate = dict(control, arm='hex', asr_calls=10, asr_input_seconds=60.)
    assert hex_benchmark.compare([control, candidate])['failed'] == 0
    candidate.update(word_errors=7, cold_process_to_first_text_s=9., warm_latest_text_age_p95_s=6.)
    checks = {c['check']: c['passed'] for c in hex_benchmark.compare([control, candidate])['checks']}
    assert not checks['aggregate_word_errors']
    assert not checks['cold_process_to_first_text_s']
    assert not checks['warm_latest_text_age_p95_s']
    assert checks['asr_calls'] and checks['asr_input_seconds']
    with pytest.raises(ValueError, match='reference_sha256'):
        hex_benchmark.compare([control, dict(candidate, reference_sha256='changed')])


def test_hex_preflight_failure_never_creates_a_trial(tmp_path, monkeypatch):
    output = tmp_path / 'trial'
    monkeypatch.setattr('sys.argv', ['benchmark', '--control', '/unused', '--candidate', '/unused',
                                    '--output-dir', str(output), '--speaker-model-dir', str(tmp_path / 'missing')])
    with pytest.raises(ValueError, match='Pre-cache'):
        hex_benchmark.main()
    assert not output.exists()


def test_three_way_acceptance_keeps_the_same_canonical_latency_budget():
    control = dict(case='alternating', repetition=1, arm='control', word_errors=6,
                   speaker_word_errors=6, labeled_word_fraction=1., hypothesis_speakers=2,
                   cold_process_to_first_text_s=5., first_two_speakers_s=18.,
                   warm_latest_text_age_p95_s=2., stop_to_completed_s=.5,
                   asr_calls=50, asr_input_seconds=200., reference_sha256='same',
                   plan_sha256='same', model={'name': 'same'})
    slow = dict(control, arm='hex', asr_calls=10, asr_input_seconds=60., cold_process_to_first_text_s=15.)
    hybrid = dict(control, arm='hybrid', asr_calls=30, asr_input_seconds=120.)
    result = hybrid_benchmark.acceptance([control, slow, hybrid])
    assert result['hex']['failed'] == 1
    assert result['hybrid']['failed'] == 0
    hybrid['cold_process_to_first_text_s'] = 6.
    assert hybrid_benchmark.acceptance([control, slow, hybrid])['hybrid']['failed'] == 1


def test_live_hybrid_replay_audit_rejects_premature_or_different_hints(hybrid_oracle, tmp_path):
    session = tmp_path / 'sessions/one'
    session.mkdir(parents=True)
    with wave.open(str(benchmark.ROOT / 'experiments/transcription_benchmarks/audio/audio_15s_16k_mono.wav')) as audio:
        pcm = audio.readframes(audio.getnframes())
    trace = []
    for source in ('microphone', 'system'):
        path = session / f'{source}.pcm'
        path.write_bytes(pcm)
        trace.extend(dict(source=source, **h) for h in hex_benchmark.cuts(hybrid_oracle, path, source, 1600))
    assert trace
    output = tmp_path / 'hybrid-live-hints.jsonl'
    output.write_text(''.join(json.dumps(h) + '\n' for h in trace))
    assert all(r['live_hints_match_independent_oracle'] for r in hybrid_benchmark.audit_hints(tmp_path, hybrid_oracle).values())
    for field, value in [('end_frame', trace[0]['end_frame'] + 320),
                         ('available_at_frame', trace[0]['end_frame'] - 1)]:
        changed = [dict(h) for h in trace]
        changed[0][field] = value
        output.write_text(''.join(json.dumps(h) + '\n' for h in changed))
        with pytest.raises(ValueError):
            hybrid_benchmark.audit_hints(tmp_path, hybrid_oracle)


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


@pytest.mark.parametrize("pipeline", [None, "canonical"])
def test_process_observer_records_real_cli_events_and_independent_model_calls(accounting_session, pipeline):
    session = accounting_session
    if pipeline is not None:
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
    assert all('reading_changes' in data and 'conversation' not in data and 'timeline' not in data for data in updates)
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


def test_speaker_work_uses_the_exact_saved_system_pcm_and_one_loaded_worker(accounting_session, monkeypatch):
    session = accounting_session
    worker = session.root / "speakers"
    monkeypatch.setenv("SYSTEM_ONLY", "1")
    for key in ("SPEAKER_PROCESS_LOG", "SPEAKER_AUDIO_LOG"):
        monkeypatch.setenv(key, session.env[key])
    directory = session.root / "speaker-measurement"
    saved = directory / "sessions" / "one"
    saved.mkdir(parents=True)
    (saved / "microphone.pcm").write_bytes(bytes.fromhex("010000400080"))
    (saved / "system.pcm").write_bytes(bytes.fromhex("000000000040"))
    measured = benchmark.measure_speaker_work(worker, session.root / "unused-models", directory)
    received = Path(session.env["SPEAKER_AUDIO_LOG"] + ".pcm")
    assert received.read_bytes() == (saved / "system.pcm").read_bytes()
    assert measured["audio_requests"] == 1
    assert measured["processed_input_seconds"] == 3 / 16000
    assert measured["setup_seconds"] >= 0
    assert measured["finalize_request_wall_seconds"] >= 0
    assert measured["warm_mean_request_seconds"] is None
    assert len(Path(session.env["SPEAKER_PROCESS_LOG"]).read_text().splitlines()) == 1


def test_missing_model_cache_cannot_silently_turn_startup_into_a_download(tmp_path):
    with pytest.raises(ValueError, match="Pre-cache"):
        benchmark.require_speaker_cache(tmp_path)


def test_seeded_noise_retains_overlap_and_changes_both_tracks(tmp_path, voices):
    reference = benchmark.prepare_case(tmp_path / "clean", "overlap", voices)
    for name in ("a", "b"):
        noisy = benchmark.prepare_case(tmp_path / name, "noisy-overlap", voices)
        assert noisy["turns"] == reference["turns"]
        assert noisy["overlapping"]
    for track in ("system.wav", "microphone.wav"):
        assert (tmp_path / "a" / track).read_bytes() == (tmp_path / "b" / track).read_bytes()
        assert (tmp_path / "a" / track).read_bytes() != (tmp_path / "clean" / track).read_bytes()
