# Recovered May 3 transcription benchmark — 29m47s on M5 Max

Source confirmed from the owner-provided lead: [Cozinha de Pedra, Aula Gratuita](https://www.youtube.com/watch?v=QSdh8Gj0mEg), 2023-04-07. Public audio format AAC 140-1, normalized PCM signed 16-bit mono 16 kHz, duration 1787.58825s, 57,202,902 bytes. Historical normalized file 1787.54175s (57,201,414 bytes), unavailable; this is the same recording but not a byte-identical original. Six 10s windows sampled at 5, 60, 120, 180, 250 and 275s in the preserved 5-minute WAV had Pearson correlations 0.977–0.986 at identical +581 sample (36.31ms) offset. The recovered version is 46.5ms longer; no trimming or padding. Hashes and partition boundaries in provenance.json. Original 29m47 ASR reference is the historical May Parakeet ONNX `transcript_29m47_inprocess_chunked_2min_overlap2.json`, 5931 normalized words. **ASR disagreement, NOT human-reference WER.** No decoded media, reference text or transcripts are distributed.

All 11 first pairs completed and produced identical normalized text between cold and warm. Parent process wall from spawn to first complete result, then immediate second complete result with resident model; separate independent original CLI wall from spawn through exit for engines with CLI. Cold/warm canonical workers use 67 contiguous 25–30s quiet-cut PCM parts (except final remainder); CLI uses original 120s + 2s overlap; other internal chunking differs. All input samples preserved, runs serial, no model downloads in timing. No thermal stability assumption or background-load control. One pair per model for the first round; an alternating repeat of old/current INT8 is reported below.

| Model | Cold result s | Warm result s | CLI wall s | Cold disagreement | Warm disagreement | CLI disagreement | Warm realtime |
|---|---:|---:|---:|---:|---:|---:|---:|
| old-int8 | 50.852 | 71.945 | 56.765 | 5.513% | 5.513% | 3.473% | 24.8× |
| current-int8 | 55.835 | 58.429 | 70.592 | 5.513% | 5.513% | 3.473% | 30.6× |
| blood-fixed | 68.702 | 83.245 | 80.584 | 4.013% | 4.013% | 4.013% | 21.5× |
| batch1 | 69.739 | 67.113 | — | 5.244% | 5.244% | — | 26.6× |
| batch8 | 61.605 | 65.350 | — | 5.294% | 5.294% | — | 27.4× |
| redux | 20.496 | 15.821 | 19.187 | 11.297% | 11.297% | 11.431% | 113.0× |
| ultra | 14.824 | 10.711 | 15.443 | 7.857% | 7.857% | 7.638% | 166.9× |
| phonon | 14.569 | 6.988 | 15.528 | 17.788% | 17.788% | 17.990% | 255.8× |
| tinyasr-common | 15.432 | 12.785 | — | 10.774% | 10.774% | — | 139.8× |
| mlx-parakeet-tuned | 36.757 | 45.976 | — | 9.627% | 9.627% | — | 38.9× |
| mlx-whisper-turbo | 55.990 | 60.391 | — | 8.869% | 8.869% | — | 29.6× |

Historical May benchmark: earlier measured external wall 141.461281s (12.64×), internal 12.6679×; README later cites 13.38×, not assumed to be same timing implementation. First recovered old CLI 56.765s (31.49×), 2.49× less wall time than historical, but not a controlled hardware-only experiment because source encoding and runtime conditions differ. Current CLI 70.592s (25.32×), same exact output hashes as old at CLI and both resident passes. Variance between this single old/current pair does not establish regression. Resident warm fastest is Phonon, but its ASR-reference disagreement is highest; Ultra and TinyASR are other high-speed options. The old ASR reference is biased toward the Parakeet baseline and cannot rank true accuracy. Native Whisper.blood is English-only and therefore not evaluated on this Portuguese recording. Historical Large-v3 CPU and MPS were measured on the earlier common 120s prefix (MPS failed); unchunked MLX Parakeet not measured on this full recording because historical long-file runs caused machine resource exhaustion. No extrapolation as if measured.

## Reproduction

Recover the public source video with an authorized copy of AAC format 140 (recorded format 140-1). `ffmpeg -i source.m4a -vn -ar 16000 -ac 1 -c:a pcm_s16le audio_full_16k_mono.wav`. Keep all media in scratch, compare WAV SHA from provenance. Copy three Python scripts to the same scratch directory as `audio_full_16k_mono.wav`; use `prepare_recovered.py --wav audio_full_16k_mono.wav --historical-reference /path/to/archived/transcript_29m47_inprocess_chunked_2min_overlap2.json --preserved-prefix /path/to/audio_5min_16k_mono.wav --out .` (requires NumPy, SciPy). The manifest contains private reference text and is not included. Set HISTORICAL_FSCRIPT_DIR, TINYASR_BENCH_DIR, PARAKEET_BATCH_BENCH_DIR and WARM_WORKERS_DIR to previous run scratch directories; see sibling 2026-12-29-original-reproduction and 2026-12-29-native-whisper-blood reports and build scripts/harnesses. Use pinned May commit 16e21bcd7e17ae7c02529cb3c5a800bbb06583b4 and current measured binary from df7e20ee691a6b196728b964ab458431990eb2fc; same INT8 weights. `compare_recovered.py full 1 current-int8 old-int8 blood-fixed batch1 batch8 redux ultra phonon tinyasr-common mlx-parakeet-tuned mlx-whisper-turbo` in historical legacy environment with rapidfuzz. All raw outputs and manifests stay in scratch. Repeat old/current in alternating order, retain first pair and subsequent pairs separately.

## Alternating INT8 repeat — three independent pairs per version

The initial 11-arm comparison above remains unchanged, with two new repeats per old/current INT8 (rep 2 current then old; rep 3 old then current). Same audio, weights, partitions, process timings and ASR reference. CLI total uses independent original-command invocations; no process exit included in resident results. All six pairs valid, identical hashes across old/current within each protocol, and all cold/warm ASR disagreement 5.513% (CLI 3.473%). Report medians and full ranges (seconds); not a controlled machine-idle performance measurement.

| Version | Cold median (range s) | Warm median (range s) | CLI wall median (range s) | CLI realtime |
|---|---:|---:|---:|---:|
| old-int8 | 52.162 (50.852–58.750) | 54.656 (53.048–71.945) | 60.797 (56.765–118.404) | 29.40× |
| current-int8 | 55.835 (51.825–83.659) | 58.429 (52.386–113.760) | 65.162 (64.370–70.592) | 27.43× |

Current median is 7.0% slower cold, 6.9% slower warm, and 7.2% slower CLI wall on this run, but the small sample and wide overlapping ranges (and differing timing directions between individual repetitions) do not establish a reproducible regression. Historical 141.461s external vs recovered old CLI median 60.797s = 2.33× acceleration, same recording but not byte-identical and not a controlled hardware-only experiment. The current CLI median is 2.17× faster than that historical run. No absolute WER claim; no paid calls.

Repeat reproduction: In compare_recovered.py, expose `run_pair` by guarding the final CLI loop under `if __name__ == "__main__":`; then invoke `run_pair("full", arm, rep)` in order (current,2),(old,2),(old,3),(current,3) using the same scratch input and environment. Preserve initial results and repeat metrics separately.
