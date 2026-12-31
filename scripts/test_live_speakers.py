#!/usr/bin/env python3
"""Real local-model E2E and arrival-fragmentation differential acceptance.

Public speech only; no capture devices, GUI, external note agents or private audio.
Model weights download on first use unless --model-dir already contains them.
"""
import argparse
import array
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import threading
import time
import wave

ROOT = Path(__file__).resolve().parents[1]


def fixture_audio():
    sources = [
        (ROOT / 'experiments/transcription_benchmarks/audio/audio_15s_16k_mono.wav',
         '1c60dacdd6d4e9d430e5f0e93e9e5d0f3eb20611ce2535588897e9db3bdfef95'),
        (ROOT / 'tests/fixtures/jfk.wav',
         '59dfb9a4acb36fe2a2affc14bacbee2920ff435cb13cc314a08c13f66ba7860e'),
    ]
    voices = []
    for path, expected in sources:
        assert hashlib.sha256(path.read_bytes()).hexdigest() == expected, path
        with wave.open(str(path), 'rb') as audio:
            assert (audio.getframerate(), audio.getnchannels(), audio.getsampwidth()) == (16000, 1, 2)
            pcm = array.array('h', audio.readframes(6 * 16000))
        if sys.byteorder != 'little':
            pcm.byteswap()
        voices.append([sample / 32768 for sample in pcm])
    silence = [0.0] * 16000
    return voices[0] + silence + voices[1] + silence + voices[0] + silence + voices[1] + silence


def run(binary, model_dir, samples, width, *, require_two_by_20s=True):
    environment = dict(os.environ, FSCRIPT_MEETING_SPEAKERS_MODEL_DIR=str(model_dir))
    process = subprocess.Popen([str(binary)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               stderr=subprocess.PIPE, env=environment, text=True)
    watchdog = threading.Timer(120, process.kill)
    watchdog.start()
    began = time.monotonic()
    try:
        ready = json.loads(process.stdout.readline())
        assert ready['type'] == 'ready' and ready['version'] == 1
        assert ready['input_sample_rate'] == 16000 and ready['system_only']
        setup = time.monotonic() - began
        updates, latencies = [], []
        for start in range(0, len(samples), width):
            request = dict(action='audio', start_frame=start, samples=samples[start:start + width])
            encoded = json.dumps(request, separators=(',', ':'), allow_nan=False)
            assert len(encoded) <= 512 * 1024
            before = time.monotonic()
            process.stdin.write(encoded + '\n')
            process.stdin.flush()
            update = json.loads(process.stdout.readline())
            latencies.append(time.monotonic() - before)
            assert update['version'] == 1 and update['type'] == 'update', update
            assert update['processed_frames'] == min(start + width, len(samples))
            if 'confirmed_frames' in update:
                assert 0 <= update['confirmed_frames'] <= update['processed_frames']
                if updates and 'confirmed_frames' in updates[-1]:
                    previous = updates[-1]
                    assert update['confirmed_frames'] >= previous['confirmed_frames']
                    if require_two_by_20s:
                        # Same finalized prefix, allowing Rust's two-second
                        # holdback for short-gap smoothing and model context.
                        for tick in range(int(max(previous['replace_from_s'], update['replace_from_s']) * 10) + 1,
                                          int((previous['confirmed_frames'] / 16000 - 2) * 10)):
                            instant = tick / 10
                            labels = [{t['speaker'] for t in u['turns'] if t['start_s'] <= instant < t['end_s']}
                                      for u in (previous, update)]
                            assert labels[0] == labels[1], ('confirmed speaker prefix changed', instant, labels)
            assert all(0 <= t['start_s'] < t['end_s'] <= update['processed_frames'] / 16000
                       for t in update['turns'])
            updates.append(update)
        if require_two_by_20s:
            assert len({t['speaker'] for u in updates if u['processed_frames'] <= 20 * 16000
                        for t in u['turns']}) == 2, 'Two identities must appear before finish'
        finishing = time.monotonic()
        process.stdin.write('{"action":"finish"}\n')
        process.stdin.flush()
        completed = json.loads(process.stdout.readline())
        finish_seconds = time.monotonic() - finishing
        process.stdin.close()
        code = process.wait(timeout=10)
        assert code == 0, process.stderr.read()
        assert completed['type'] == 'completed'
        assert completed['processed_frames'] == len(samples)
        assert not process.stdout.read().strip(), 'Unexpected output after completion'
        return dict(setup_seconds=setup, max_request_seconds=max(latencies),
                    mean_request_seconds=sum(latencies) / len(latencies),
                    audio_requests=len(latencies), audio_request_wall_seconds=sum(latencies),
                    audio_request_seconds=latencies,
                    finalize_request_wall_seconds=finish_seconds,
                    processed_input_seconds=len(samples) / 16000,
                    first_request_seconds=latencies[0],
                    warm_mean_request_seconds=sum(latencies[1:]) / len(latencies[1:]) if len(latencies) > 1 else None,
                    final=completed,
                    before_finish=updates[-1])
    finally:
        watchdog.cancel()
        if process.poll() is None:
            process.kill()
            process.wait(timeout=5)
        for stream in (process.stdin, process.stdout, process.stderr):
            stream.close()


def dominant(turns, start, end):
    durations = {}
    for turn in turns:
        overlap = max(0, min(end, turn['end_s']) - max(start, turn['start_s']))
        durations[turn['speaker']] = durations.get(turn['speaker'], 0) + overlap
    speaker, duration = max(durations.items(), key=lambda item: item[1])
    assert duration >= 0.5, (start, end, durations)
    return speaker


def transport_failures(binary, model_dir):
    environment = dict(os.environ, FSCRIPT_MEETING_SPEAKERS_MODEL_DIR=str(model_dir))
    checks = [('', False), ('{"action":"finish"}', False),
              ('{"action":"finish","extra":1}\n', False),
              ('{"action":"audio","start_frame":1,"samples":[0]}\n', False),
              ('x' * (512 * 1024 + 1) + '\n', False),
              ('{"action":"finish"}\n', True)]
    for payload, success in checks:
        result = subprocess.run([str(binary)], input=payload, capture_output=True,
                                env=environment, text=True, timeout=20)
        assert (result.returncode == 0) == success, (result.returncode, result.stderr)
        events = [json.loads(line) for line in result.stdout.splitlines()]
        assert events[0]['type'] == 'ready'
        assert len(events) == (2 if success else 1), events
        if success:
            assert events[-1]['type'] == 'completed' and events[-1]['turns'] == []
            assert events[-1]['processed_frames'] == 0
        else:
            assert any(line.startswith('Speaker worker:') for line in result.stderr.splitlines()), result.stderr


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', type=Path, required=True)
    parser.add_argument('--model-dir', type=Path, required=True)
    parser.add_argument('--report', type=Path, required=True)
    args = parser.parse_args()
    samples = fixture_audio()
    results = [run(args.binary.resolve(), args.model_dir.resolve(), samples, width)
               for width in (16000, 8000)]
    # Exercise the live handoff and prove offline refinement crosses the 60 s tail.
    long_run = run(args.binary.resolve(), args.model_dir.resolve(), samples * 3,
                   16000, require_two_by_20s=False)
    assert long_run['before_finish']['replace_from_s'] > 0
    assert long_run['before_finish']['turns']
    completed = long_run['final']
    assert completed['refined'] and completed['replace_from_s'] == 0
    assert any(t['start_s'] < 10 for t in completed['turns'])
    assert any(t['end_s'] > 70 for t in completed['turns'])
    transport_failures(args.binary.resolve(), args.model_dir.resolve())
    intervals = [(0, 6), (7, 13), (14, 20), (21, 27)]
    for result in results:
        assert 0 < result['before_finish']['confirmed_frames'] <= len(samples)
        assert result['final']['confirmed_frames'] == len(samples)
        turns = result['final']['turns']
        identities = [dominant(turns, *interval) for interval in intervals]
        assert identities[0] == identities[2] and identities[1] == identities[3], identities
        assert identities[0] != identities[1], identities
        assert len({t['speaker'] for t in turns}) == 2, turns
        result['voice_order'] = identities
        # No finish-only identity discovery or mass reassignment.
        assert [dominant(result['before_finish']['turns'], *i) for i in intervals] == identities
    # Equivalent audio arrivals must preserve identity and approximate boundaries.
    left, right = [r['final']['turns'] for r in results]
    compared = 0
    for tick in range(280):
        instant = tick / 10
        labels = [{t['speaker'] for t in turns if t['start_s'] <= instant < t['end_s']}
                  for turns in (left, right)]
        compared += labels[0] == labels[1]
    assert compared / 280 >= 0.9, f'Fragmentation changed {280 - compared}/280 frames'
    machine = subprocess.check_output(['sysctl', '-n', 'machdep.cpu.brand_string'], text=True).strip()
    report = dict(audio_seconds=len(samples) / 16000, arrival_seconds=[1, 0.5],
                  machine=machine, architecture=platform.machine(), macos=platform.mac_ver()[0],
                  setup_scope='Worker readiness after spawn, including model load/download; excludes Swift build',
                  request_scope='JSONL write, local inference and response decode; excludes JSON request encoding',
                  capture_opened=False, device='local Core ML, SDK defaults',
                  differential_frame_agreement=compared / 280, results=results)
    args.report.write_text(json.dumps(report, indent=2) + '\n')
    print(f'Passed: two persistent speakers before finish; {compared}/280 matching arrival frames')


if __name__ == '__main__':
    main()
