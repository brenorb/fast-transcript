"""Reproducible Hex chunk-boundary oracle and paired canonical-pipeline trial."""
from __future__ import annotations

import array
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import wave

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent


def verify_upstream():
    provenance = json.loads((HERE / 'upstream.json').read_text())
    for name, expected in provenance['sha256'].items():
        actual = hashlib.sha256((HERE / 'vendor/hex' / name).read_bytes()).hexdigest()
        if actual != expected:
            raise ValueError(f'Pinned Hex source changed: {name}')
    return provenance


def build_oracle(output):
    verify_upstream()
    subprocess.run(['rustc', '--edition', '2024', '-O', str(HERE / 'oracle.rs'),
                    '-o', str(output)], check=True)
    return output


def cuts(oracle, pcm, source, feed_frames=320):
    result = subprocess.run([str(oracle), str(pcm), source, str(feed_frames)],
                            capture_output=True, text=True, check=True)
    return [json.loads(line) for line in result.stdout.splitlines()]


def make_plan(oracle, directory):
    tracks = {}
    for source in ('microphone', 'system'):
        wav = directory / f'{source}.wav'
        with wave.open(str(wav)) as audio:
            if (audio.getnchannels(), audio.getsampwidth(), audio.getframerate()) != (1, 2, 16000):
                raise ValueError('Expected mono 16-kHz PCM16')
            frames = audio.getnframes()
            data = audio.readframes(frames)
        pcm = directory / f'{source}.oracle.pcm'
        pcm.write_bytes(data)
        decisions = cuts(oracle, pcm, source)
        through = 0
        for cut in decisions:
            if not (cut['core_start_frame'] == through
                    and 0 <= cut['input_start_frame'] <= through < cut['core_end_frame']
                    <= cut['available_at_frame'] <= frames):
                raise ValueError('Noncontiguous or noncausal chunk plan')
            through = cut['core_end_frame']
        dropped = frames - through
        # Hex omits a final <300-ms remainder. Preserve actual retained audio
        # in our experiment rather than silently dropping a possible short word.
        if dropped:
            decisions.append(dict(core_start_frame=through, core_end_frame=frames,
                                  input_start_frame=through, available_at_frame=frames,
                                  final_only=True))
        tracks[source] = dict(frames=frames, pcm_sha256=hashlib.sha256(data).hexdigest(),
                              oracle_unemitted_tail_frames=dropped, cuts=decisions)
    plan = dict(version=1, rate=16000, oracle=verify_upstream(), tracks=tracks)
    path = directory / 'hex-plan.json'
    path.write_text(json.dumps(plan, indent=2) + '\n')
    return path
