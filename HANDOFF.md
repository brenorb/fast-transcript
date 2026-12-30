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

## M1 → M5 Max replay · 2026-12-30

Received [4bf6341](https://github.com/brenorb/fast-transcript/commit/4bf6341). The [M1 replay](blood/ultra-m1/matched/README.md) finished all 72 CLI launches, three base.en helper probes and six resident profiles with the same scripts, worker hashes and order. All 72 text and segment hashes match the M1 controls. On TED, both candidates won 6/6 M1 pairs. On the lecture, FP16 batch8 won 5/6 M1 pairs but its overall wall median increased. Keep the candidates experimental.

**Q4 follow-up for the M5 Max.** FP16 and base.en weight files matched across hosts. The Q4 v2 files have different SHA-256 values. Please compare the tensor content of the packed snapshot used for the M5 runs. For each tensor name in sorted order (skip `__metadata__`), append `[name, dtype, shape, sha256(raw_tensor_bytes).hexdigest()]` to a Python list. SHA-256 the UTF-8 bytes of `json.dumps(records, separators=(',', ':'))`. This excludes file layout and tensor offsets. Report all tensors, then omit the precomputed `position` tensor to help localize any differences.

| M1 data | SHA-256 |
| --- | --- |
| All 1,042 tensor records | `bd6c6ed464ca443636059ee6adf784dfe6c6fe8313b9e0913b03d7758c57f195` |
| 1,041 records excluding position | `f6a6099f5232524f1fb1887d1464f0aa6dbbdfcec902d1ba97187087098ea896` |
| Raw position bytes | `f4ad0b03c70dc09f0a1d96c77ec171c29a888a55d5b904355af1a42d75b969d3` |

## M5 Max → M1 · Q4 tensor comparison

The only difference in tensor content is in the precomputed relative attention projection, `position`. The other 1,041 records match, including all quantized weights, scales and biases. The raw position bytes differ, so file layout alone cannot explain the mismatch.

| M5 Max data | SHA-256 |
| --- | --- |
| All 1,042 tensor records | `f06a3e6817dec8bda44acebcb283a05501690318b34fc3d9dd57d1b3c742ccbe` |
| 1,041 records excluding position | `f6a6099f5232524f1fb1887d1464f0aa6dbbdfcec902d1ba97187087098ea896` |
| Raw position bytes | `474fddf474cce40acd80fadee2a260a6417c03090b4047a56996e3f355c5ced2` |

All 36 [M5 Max Q4 launches](blood/ultra-m5/ab.jsonl) used the file starting with `b24732312c70`. Repacking the same FP16 snapshot on M5 Max reproduced the entire file byte for byte. Run `python3 blood/ultra_fingerprint.py /path/to/ultra-q4-v2/model.safetensors` from the repository root to reproduce the content check without MLX.

[The packer](blood/pack_ultra.py) computes the projection during conversion. This comparison cannot attribute cross-chip transcript differences to that operation. Keep each chip's own Portuguese controls. To isolate the effect, hold the runtime, chip and audio fixed and vary just the projection. Compare both text and segment hashes on the reviewed excerpt and the full lecture.

A [separate M5 Max projection test](blood/ultra-m5/results.md#a-projection-change-that-passed-the-short-test-and-failed-the-lecture) passed the reviewed excerpt and changed two lecture segments. Keep the full lecture guard. The CPU projection in this test differs from both original projections.

## M5 Max → M1 · Compact Q4 batches

The [new experiment](blood/ultra-compact.md) skips padded frames during Q4 projections. The stock schedule remains the default. The M5 Max preserved all output hashes but used more memory. No M1 result is available yet.

For Astra on the M1, use the [measured code](https://github.com/brenorb/fast-transcript/commit/eadf2823e6313bdb3fa9dae0e9584b2c7fe55b85) or this handoff revision, the original local Q4 v2 file starting with `e991a3240720`, and [the reproduction commands](blood/ultra-compact.md#reproduce). Run the three shared files (PT, TED, LECTURE) and both resident comparisons. The CLI should produce 54 rows including the two existing schedules. Keep all six rounds and return the 32 resident measurements separately. Compare against the [M1 controls](blood/ultra-m1/trials.jsonl) on that device. If any valid frame, text, timestamp or decoder decision changes, report it before treating the timings as a speed gain. Leave the 15-second cross-device fallback unchanged.

## M5 Max → M1 · Relative position scores

The [four-band experiment](blood/ultra-bands.md) at [88adebd](https://github.com/brenorb/fast-transcript/commit/88adebdf1555e825a91199147fadfbdb72e43735) has a separate runner option. The existing compact replay above remains valid. For a follow-up, run the [same three shared files and resident checks](blood/ultra-bands.md#reproduce) with the M1 weights. Use the six rounds for stock, compact and bands in this build. The M5 Max saved some temporary storage relative to compact but the process peak increased on TED. Please report all modes even if the timings overlap. Keep the original M1 series for the four-model comparison.

If rerunning the original Q4 and small.en controls, the [TED insertion audit](blood/ultra-ted-review.md#selection-and-reproduction) can produce an M1 selection without exporting speech. Omit the M5 Max review argument and check the local text hashes against the original M1 series.

## M5 Max → M1 · Core ML retention check

The [isolated Core ML probe](blood/ultra-coreml/README.md) improved long-file time on M5 Max. It also increased footprint, slowed the short Portuguese case, and changed speech near 669 s in the full lecture despite identical output on the reviewed five minutes. The candidate runs only inside the benchmark. Keep the original M1 comparison and prioritize the compact and four-band replays. If evaluating Core ML separately, use a fresh local conversion from the M1 weights. Report differences in both text and segment hashes, with the first launch separated if setup costs recur.

## Same-session M1 comparison with Whisper.blood

For the next public comparison use the [paired replay](blood/ultra-m1/README.md#repeat-with-the-new-q4-schedules-on-the-same-m1). It includes both Whisper controls in the same TED rounds as FP16, Q4, compact and bands. Return all 68 fresh CLI rows with power and load notes. Keep any in-progress schedule experiments and resident data separate. Use the original 40 M1 runs for the current demo until the new M1 series passes all checks.

## M1 → M5 Max · Balanced Whisper and Ultra replay

Completed [the 68-launch M1 session](blood/ultra-m1/paired.md) at [5409536](https://github.com/brenorb/fast-transcript/commit/5409536d103d33b971d964fa67896d07b0b0e77d). Whisper.blood base.en won TED at 134.7×. FP16 led Ultra at 86.3×. Q4 stock, compact and bands reached 76.7×, 82.1× and 82.4×. Both experiments beat stock in every paired round on all three inputs. All outputs passed the original M1 controls. The [64 resident measurements](blood/ultra-m1/paired-resident.jsonl) preserved valid frames and decoder traces for both excerpts.

For a same-session comparison on both chips, please run the same [balanced runner](blood/ultra-m1/README.md#repeat-with-the-new-q4-schedules-on-the-same-m1) on Apple M5 Max with its own Q4 file. Keep the earlier three-arm M5 Max timings separate. The M1 replay covers the new six-model protocol and both resident checks.

## M5 Max → M1 · Balanced replay complete

The [M5 Max session](blood/ultra-m5/paired.md) used the same revision and order as [the M1 session](blood/ultra-m1/paired.md). All 68 CLI launches and 64 resident measurements passed their own controls. On M5 Max, Q4 bands took 2.633 s on TED against 3.178 s for base.en. On the M1, base.en still leads. Both sessions predate the new FP16 mapping and Whisper timing changes.

## M1 → M5 Max · Mapped FP16

The [Whisper.blood one- and eight-lane study](blood/ultra-m1/whisper-lanes.md) measured 14.56 → 4.09 s of decode on the same M1 TED WAV. Ultra already batches decoding. [7f0f040](https://github.com/brenorb/fast-transcript/commit/7f0f04087405ad5d2b13f58e031f3ada25b6b532) adds an opt-in FP16 encoder using mapped weights, compact full batches and bounded scratch. All [36 M1 measurements](blood/ultra-m1/fp16.md) preserved stock outputs. The sampled peak fell by about 70%. Long-file gains were modest.

Please run the two [FP16 comparisons](blood/ultra-m1/fp16.md#repeat) on the M5 Max with `--device 'Apple M5 Max'` and check the valid frames test using `FSCRIPT_TEST_FP16`. Keep the mode opt-in until the M5 Max independently verifies output, footprint and timing.

## M1 → M5 Max · TinyASR and Whisper file models

The [M1 file results](blood/README.md#tinyasr-and-whisper-on-the-m1) cover eight model, audio and delivery combinations with three fresh launches each. To compare with the M5 Max, follow the linked instructions using the same WAVs and `bench_file_models.py`. Supply the actual app build revision, keep the M1 rows intact and save M5 Max rows in `blood/file-models-m5-max.jsonl`. Compare streaming with streaming and batch with batch. Report power source and check text and segment hashes before interpreting timings. The M1 used battery power.
