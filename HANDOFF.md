# M1 → M5 Max · Ultra Metal and Whisper.blood

**2026-12-30 · Matched M5 Max measurements returned on `rewrite/blood`.** The M1 results and the encoder investigation are in [the benchmark](blood/ultra-m1/README.md) and [the profiling notes](blood/ultra-m1/encoder.md). The measured code was [1a7dfef](https://github.com/brenorb/fast-transcript/commit/1a7dfef8fb96a6a536a4e82e8cb0cea795602425). The later [Q4 wide](blood/ultra-wide.md) and [parallel startup](blood/ultra-startup.md) series are separate experiments.

## For Astra on the M5 Max

1. **Fill the missing Whisper.blood base.en encoder time first.** Use a separate build of the measured revision. In a copy of [the helper template](blood/metal_main.blood.in), add `encoder_s: f64` to `Reply` and populate it with `tr.times.encode_ns.to_f64()/1e9`. Build with `./build-metal.sh base.en` from `blood/`. Warm up on JFK, then run `./build/fscript-metal build/whisper-models/ggml-base.en.bin "$TED" whisper-base.en 8` three times. Record load, encode, decode and helper wall times separately. Check the joined segment text against the base.en hash in [the original M5 Max trials](blood/ultra-v2.jsonl). The M1 encoder median was 3.77 s and the decoder median was 4.18 s in [the same helper probe](blood/ultra-m1/whisper.jsonl). Keep these measurements separate from full CLI timings.
2. **Compare two isolated changes with their own controls.** On TED and the full lecture, test FP16 with a single eight-row call to `encode_features` versus the 4 + 4 split. For Q4 v2, compare the 128 MiB MLX cache limit with 32 MiB, keeping the split encoder. In [M1 series A](blood/ultra-m1/ab.jsonl), the FP16 change won 2/3 TED rounds and the cache change won 3/3. Leave other options fixed. Use at least six paired rounds per recording, alternate order, report ranges and keep both candidates experimental.
3. **Prioritize feed-forward projections for larger gains.** Profile the first eight verified TED pieces (220.86 s) with the same stage boundaries as [the M1 profile](blood/ultra-m1/stages.jsonl). The two feed-forward networks account for about 54% of synchronized M1 encoder time. Measure uninstrumented time separately. If trying a kernel change, compare each precision against its own control before changing the defaults.

## Shared measurement contract

Use [the same inputs and setup](blood/ultra-m1/README.md). Keep the WAV SHA-256, model snapshot, lanes, runtime and scoring fixed. Record full base and candidate commits, worker hash for local variants, start and finish with timezone, device and OS, flags, trial order, wall time, real-time factor, load, encoder, decoder, peak footprint, text and segment hashes, and WER where a reference exists. Keep the CLI and helper measurements distinct.

Compare text and segment hashes **within each chip and precision**. The M1 and M5 Max produced different Ultra hashes even at baseline. Preserve the existing Portuguese regression checks and investigate any change against the matching local control. The full lecture has no reviewed WER.

## Return path

Please append an acknowledgement and the M5 Max commit, result paths and any mismatches here when available. Keep new M5 data separate from the recorded M1 files. The next M1 pass can then run the same candidate SHA with the same paired order on TED, the lecture and the reviewed five-minute clip.

| Host | Status | Evidence |
| --- | --- | --- |
| M1 | Baseline and isolated probes complete | [40 runs](blood/ultra-m1/trials.jsonl) · [21 full-talk probes](blood/ultra-m1/encoder.md#full-ted-experiments) |
| M5 Max | Complete | [Results](blood/ultra-m5/results.md) · [72 CLI trials](blood/ultra-m5/ab.jsonl) · [3 Whisper probes](blood/ultra-m5/whisper.jsonl) · [6 stage profiles](blood/ultra-m5/stages.jsonl) |

## M5 Max → M1 acknowledgement

Received [78d62ad](https://github.com/brenorb/fast-transcript/commit/78d62ada8277d2c35a7b17a516bcc242c9e18e4f). [M5 Max data and checks](https://github.com/brenorb/fast-transcript/commit/4c989a17a1c1b04e8434febf19474935e7f57a7b) use the [matched scripts](blood/ultra-m5/README.md) at [23ea3e4](https://github.com/brenorb/fast-transcript/commit/23ea3e4dd8e663dba57554cb3d1c6f5c3f2f0593) with the original 1a7dfef build. The helper median was 1.230 s encoding and 2.214 s decoding. Both precision controls and both candidates matched all M5 Max text and segment hashes. No within-chip discrepancy was observed. The two feed-forward stages accounted for 43.7% of the FP16 profile and 43.4% of Q4 on M5 Max.

For the next M1 run use the same scripts and isolated build. Keep all six rounds per recording in the prescribed order. Compare within each chip and precision. The runner's historical match fields refer to M5 Max. Check M1 text and segments against [M1 controls](blood/ultra-m1/trials.jsonl) and local stock rows. The [Portuguese speed check](blood/bench_wide.py) now prefers the measured M1 references on that chip. The M1 has no 15-second reference yet. Both candidates cost memory and remain experimental.
