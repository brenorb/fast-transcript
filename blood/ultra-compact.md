# Skipping padding in Q4 projections

Keep the standard schedule. On the M5 Max, the compact experiment cut median CLI time by 3.4% on TED and 4.4% on Cozinha de Pedra relative to stock. On the lecture, it saved only 5 ms over the existing wide experiment and cost an extra 23 MiB of peak footprint. It lost four of six pairs against stock on the reviewed Portuguese clip. M1 speed and memory remain unmeasured for this schedule.

[The encoder](ultra_lanes.py) packs valid frames in lane order once, then processes just those rows in the feed-forward and other framewise projections across 24 layers. It restores the time axis for each attention and depthwise convolution. Padded keys are masked, convolution receives zero padding and the decoder sees the original lengths. The GPU queue groups each feed-forward network with an adjacent operation. This comparison measures both changes together.

Only full Q4 v2 groups of eight with seven initial 25–30 second chunks qualify. The final lane can be as short as 20 ms. Early tests with one long lane and seven very short lanes changed some encoder values even though the tokens agreed. Those cases now take the stock path. The [real-model tests](test_wide.py) check exact valid-frame equality, decisions, length boundaries, irregular batches and lane isolation.

## Fresh CLI launches

[90 observations](ultra-compact.jsonl) on Apple M5 Max, macOS 27.0.1, 2026-12-30. Same CLI, model, decoder and worker in all three arms. The tested worker and binary match the [rebuilt version](https://github.com/brenorb/fast-transcript/commit/eadf2823e6313bdb3fa9dae0e9584b2c7fe55b85) byte for byte. All six orderings per file run once, with each mode in each position twice. Each cell is an independent median. Delta compares wall medians against q4. Wins count faster launches in the same round. Wall includes process startup, loading cached weights, FFmpeg, inference, JSON and teardown with the footprint sampler. CPU sums user and system time. The tree peak samples simultaneous physical footprints every 2–3 ms. Short peaks can be missed. No diarization.

| Recording | Mode | Wall s | Delta | Wins | Encoder s | Decoder s | Load s | CPU s | Peak MiB |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| TED | q4 | 2.194 | — | — | 1.742 | 0.163 | 0.092 | 0.525 | 568.8 |
| TED | wide | 2.145 | -2.2% | 5/6 | 1.690 | 0.163 | 0.092 | 0.522 | 579.7 |
| TED | compact | 2.120 | -3.4% | 4/6 | 1.650 | 0.168 | 0.094 | 0.533 | 593.7 |
| Cozinha de Pedra | q4 | 3.485 | — | — | 2.825 | 0.266 | 0.098 | 0.893 | 615.6 |
| Cozinha de Pedra | wide | 3.338 | -4.2% | 6/6 | 2.712 | 0.258 | 0.101 | 0.853 | 628.1 |
| Cozinha de Pedra | compact | 3.333 | -4.4% | 5/6 | 2.699 | 0.270 | 0.098 | 0.915 | 650.8 |
| PT 5 min | q4 | 0.630 | — | — | 0.368 | 0.035 | 0.083 | 0.163 | 519.0 |
| PT 5 min | wide | 0.635 | +0.7% | 2/6 | 0.372 | 0.036 | 0.089 | 0.170 | 530.8 |
| PT 5 min | compact | 0.631 | +0.1% | 2/6 | 0.376 | 0.040 | 0.085 | 0.168 | 552.2 |
| LibriSpeech | q4 | 0.609 | — | — | 0.303 | 0.020 | 0.112 | 0.186 | 515.8 |
| LibriSpeech | wide | 0.624 | +2.4% | 3/6 | 0.324 | 0.023 | 0.112 | 0.190 | 540.8 |
| LibriSpeech | compact | 0.578 | -5.2% | 4/6 | 0.282 | 0.020 | 0.110 | 0.183 | 560.3 |
| PT 15 s | q4 | 0.245 | — | — | 0.041 | 0.007 | 0.086 | 0.052 | 349.2 |
| PT 15 s | wide | 0.241 | -1.9% | 5/6 | 0.039 | 0.007 | 0.086 | 0.054 | 345.3 |
| PT 15 s | compact | 0.236 | -4.0% | 4/6 | 0.040 | 0.007 | 0.086 | 0.051 | 345.9 |

The 15-second recording used the same fallback path in all three modes. Its timing spread gives a sense of run-to-run noise. All 90 text and segment hashes, final segment ends, decoding steps and joint call counts matched the historical [local Q4 controls](ultra-v2.jsonl). The word edit counts stayed at 285/3,106 on TED, 10/789 on LibriSpeech, 38/988 on five-minute Portuguese and 1/37 on short Portuguese. There is no full human reference for the lecture. These runs establish output preservation on those files. They cannot be used to rank Whisper against Ultra on the M1.

## Loaded model

[Eight measured pairs per recording](ultra-compact-warm.jsonl) on one loaded model after warming both modes. The timing includes the encoder and decoder for the first eight verified pieces. Loading, file I/O, scoring and formatting are excluded. All valid encoder bytes and complete token and duration traces matched. The driver also checks these independently of the transcript hashes. Unused padded values are excluded from the encoder hash.

| Recording | Mode | Audio s | Total ms | Encoder ms | Decoder ms | MLX peak MiB |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| TED | q4 | 220.86 | 457.3 | 423.5 | 33.2 | 545.5 |
| TED | compact | 220.86 | 419.4 | 387.5 | 31.9 | 581.0 |
| PT 5 min | q4 | 213.85 | 431.1 | 396.5 | 34.3 | 537.6 |
| PT 5 min | compact | 213.85 | 384.7 | 351.3 | 33.1 | 571.2 |

[Separate allocation probes](ultra-compact-allocations.jsonl) used one instrumented worker per recording and mode, sampling Metal allocations and reading the MLX peak. Both counters overlap each other and the process measurements. All nine runs preserved local text and segment hashes.

| Recording | Metal MiB, stock / wide / compact | MLX MiB, stock / wide / compact |
| --- | ---: | ---: |
| TED | 595.8 / 599.0 / 638.0 | 545.5 / 557.7 / 581.1 |
| PT 5 min | 585.1 / 589.0 / 619.8 | 537.6 / 548.0 / 571.2 |
| Cozinha de Pedra | 595.9 / 599.0 / 629.2 | 545.5 / 557.7 / 582.8 |

## Reproduce

From blood/ use the same [Q4 v2 setup and verified WAVs](ultra-m1/README.md#method). Use the Python 3.12 [worker environment](ultra-wide.md#limits-and-reproduction) for the resident test. Set Q4, PT, TED and LECTURE to local paths. For the two remaining controls set LIBRI to the joined 50 clips and SHORT to the 15-second WAV. Every fresh trial uses one binary. The benchmark verifies the worker against the checkout, records the weight file hash and stops if a variant changes local decoding work, text or timing. Portuguese trials also check historical text and segment hashes.

```sh
./build.sh
export FSCRIPT_TEST_Q4="$Q4"
export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 UV_OFFLINE=1
unset FSCRIPT_ULTRA_PARALLEL_LOAD FSCRIPT_ULTRA_WIDE FSCRIPT_PYTHON_BINARY
python3 -m unittest test_wide
suite=../experiments/transcription_benchmarks/datasets/unified-v2
for mode in 0 1 compact; do
    FSCRIPT_ULTRA_WIDE="$mode" ./build/fscript ../tests/fixtures/jfk.wav --model ultra --lanes 8 --model-dir "$Q4" --json -D --quiet --stdout >/dev/null
done
python3 bench_wide.py "$PT" "$Q4" --compact --runs 6 --manifest "$suite/pt-5min.json"
python3 bench_wide.py "$TED" "$Q4" --compact --runs 6 --manifest "$suite/en-ted-ken-robinson.json"
python3 bench_wide.py "$LECTURE" "$Q4" --compact --runs 6
python3 bench_wide.py "$LIBRI" "$Q4" --compact --runs 6 --manifest "$suite/en-librispeech-50.json"
python3 bench_wide.py "$SHORT" "$Q4" --compact --runs 6 --manifest "$suite/pt-15s.json"
python3 bench_wide.py "$PT" "$Q4" --compact --resident --runs 8 --manifest "$suite/pt-5min.json"
python3 bench_wide.py "$TED" "$Q4" --compact --resident --runs 8 --manifest "$suite/en-ted-ken-robinson.json"
```
