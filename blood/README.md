# Fast Transcript in Blood

This branch provides a native Apple silicon transcription CLI. The native Parakeet v3 path runs independently of Cargo, the Rust executable and Python. Blood owns the CLI, media pipeline, greedy token decoding, timestamp assembly, chunk stitching, speaker alignment, JSONL stream, file delivery and export. The small C++ adapter in [tensors.cpp](tensors.cpp) runs the three ONNX graphs. FFmpeg handles decoding and resampling. This is an experimental port.

## Build and use

On Apple silicon with macOS 15+, install [Blood 0.0.26](https://github.com/anomalyco/blood/releases/tag/v0.0.26), Xcode command line tools and FFmpeg. You can also extract the Blood release under `../target/blood-toolchain/` so the build finds the compiler locally. Run from this directory.

```sh
./build.sh
./build/fscript ../tests/fixtures/jfk.wav --model onnx --text --stdout
./build/fscript recording.mp4 --start 1:30 --end 4:00 --srt
./build/fscript lecture.mp3 --last 5:00 --json --stdout
./build/fscript lecture.mp3 --stream --json
./build/fscript recording.wav --diarize coreml -n 2
./build/fscript export recording.transcript.json --format vtt --stdout
```

The build downloads a checksum-pinned ONNX Runtime 1.24.2 from Microsoft. Keep `build/lib/libonnxruntime.1.24.2.dylib` and `build/model.sh` next to the executable in that layout. The first transcription reuses the Fast Transcript cache or downloads the pinned Parakeet bundle. Use `--model-dir` or `FSCRIPT_MODEL_DIR` to point at an extracted bundle. Model files are separate from the program. Local audio stays on the machine. URL input explicitly runs yt-dlp, available on PATH or via `FSCRIPT_YT_DLP_BINARY`. It transcribes the audio locally.

Default speaker text tries FluidAudio when available. Select `--diarize coreml`, `--diarize lseend-dihard3`, or `-D` to disable. Use `FSCRIPT_DIARIZATION_BINARY` for a custom executable. Plain text, JSON, subtitles and streams default to no diarization.

Batch inference defaults to 120 s chunks with 2 s overlap. Streaming opens with 5 s of context and continues in 12 s blocks with 2 s overlap. A short trailing block is decoded with the previous one. Explicit chunk sizes override these defaults. Each chunk owns word onsets on its side of the overlap midpoint. Timestamps stay in source coordinates. Text updates are append-only. JSONL updates contain the transcript so far. The final result includes source-relative segments and raw chunks. Export reads completed JSON or an ordered JSONL stream, including from stdin.

## Experimental lane decoding

For batch transcription on Apple silicon, choose one of these paths. They keep the existing media handling, source offsets, exports and optional speaker alignment. The ordinary ONNX command still uses 120 s chunks and 2 s overlap. The default Ultra command still uses Photon. The Whisper presets support batch transcription only. See the [measurements and accuracy tradeoffs](lanes.md) before using the experimental paths.

```sh
./build.sh
./build/fscript lecture.wav --model onnx --lanes 8 --json --stdout
./build/fscript lecture.wav --model ultra --lanes 8 -D --json --stdout
./build-metal.sh base.en
./build/fscript talk.wav --model whisper-base.en --text --stdout
```

* **Parakeet v3 INT8 on CPU** uses the existing ONNX bundle. With `--lanes 1` through `--lanes 8`, split at the lowest-energy 200 ms pause between 25 and 30 seconds, on a 10 ms grid. The final piece can run to 31 seconds. The cuts match [the benchmark partitioner](../scripts/prepare_asr_benchmarks.py). The encoder processes each piece once. Each decoder step packs only live lanes into one ONNX joint call, retaining a separate frame cursor, previous token and recurrent state for each piece. Quantization can change the winning token in a batch. One lane uses the same cuts and isolates the effect of batching.
* **Parakeet Ultra on Metal** uses the same quiet cuts as the ONNX experiment. The [MLX encoder](ultra_lanes.py) normally runs up to four rows at a time to bound temporary storage across all eight lanes. The [Metal decoder](ultra.metal) reads each matrix tile once for all eight recurrent states. The [native driver](ultra.mm) keeps the model resident for the file. Select `--lanes 1` as a control with the same cuts. See the [Ultra trials](ultra.md) and the [memory, speed and accuracy comparison](ultra-v2.md).
* **English Whisper on Metal** uses [Hemant’s whisper.blood](https://github.com/Heman10x-NGU/whisper.blood/tree/504c2b633eeab9fbd8d55aac74b3d63343b93179) with a [Blood entry point](metal_main.blood.in) that returns decoded text and segment times. It splits near evenly spaced points at the quietest 200 ms within five seconds, with up to eight lanes by default. Changing `--lanes` changes both the cuts and the batch. Each lane can span many 30 s windows. For long recordings, a fresh helper handles each block of roughly 20 minutes to bound Metal allocations. Rebuild the CLI and helper together to record both `batch.encoder_seconds` and `batch.decoder_seconds`. Whisper encoding includes cross-attention cache preparation and excludes mel extraction. Ultra includes mel extraction. Compare end-to-end wall time across engines. Older Whisper helpers omit the encoder field. The helper reports token-limit warnings on stderr through fscript. Check those passages for repetitions and omissions.

The [Q4 speed benchmark](bench_wide.py) checks each fresh Portuguese run against the [Q4 v2 baseline](ultra-v2.jsonl) before printing it. It compares verbatim text and timestamped segments on the 15-second and five-minute clips and the full Cozinha de Pedra WAV. The five-minute and lecture comparisons use [M1 hashes](ultra-m1/trials.jsonl) on Apple M1. Cases without an M1 reference, including the 15-second clip, retain the M5 Max check. A cross-chip mismatch requires review. A five-minute attention quantization trial tied at 38 edits but changed words. A matching error rate alone cannot preserve punctuation, accents, repetitions or timing. Review any changed transcript independently before considering a new baseline. See the [startup comparison and reproduction commands](ultra-startup.md).

For packed Q4 v2, `FSCRIPT_ULTRA_PARALLEL_LOAD=1` starts the Metal decoder and tokenizer on a single temporary thread while MLX prepares the encoder. The worker joins the thread before reporting ready. This experiment changes startup only. The normal CLI uses serial initialization. After building, set `FSCRIPT_TEST_Q4` to the local Q4 v2 directory and run `python -m unittest test_startup` in the [MLX environment](ultra-wide.md#limits-and-reproduction) to compare decoder parameters and exercise error cleanup.

For the original **Ultra FP16** snapshot, `FSCRIPT_ULTRA_WIDE=fp16` enables an experimental mapped encoder. Run `./build.sh` and then `FSCRIPT_ULTRA_WIDE=fp16 ./build/fscript recording.wav --model ultra --model-dir "$ULTRA_DIR" --lanes 8 -D --json --stdout`. It uses the original weight file, a 96 MiB idle cache and no additional model copy on disk. Eligible eight-lane batches compact valid rows, reuse relative projections and score four attention bands. Shorter or irregular batches retain the original joint QKV operation per layer. The mapped pages still use memory and the model file must remain unchanged while open. Unset the variable for the original schedule. Set `FSCRIPT_TEST_FP16` to the same model directory and run `python -m unittest test_mapped_ultra` in the pinned MLX environment to compare valid frames and decoder decisions.

With [packed Q4 v2 weights](ultra.md#experimental-compact-ultra-weights), `FSCRIPT_ULTRA_WIDE=1` tests a wider encoder for full groups of eight lanes with at least one lane of 25 seconds or longer. The front end still processes at most four rows at a time. The 24 encoder layers share the full group and release scratch space between sublayers. See the [timings and accuracy checks](ultra-wide.md). This mode trades some additional memory for throughput on repeated batches. Fresh-process latency varied by recording. The standard schedule remains the default. Other weight layouts, incomplete groups and shorter inputs use that schedule even with the variable set.

```sh
FSCRIPT_ULTRA_WIDE=1 ./build/fscript lecture.wav --model ultra --model-dir build/ultra-q4-v2 --lanes 8 -D --json --stdout
```

The experimental `FSCRIPT_ULTRA_WIDE=compact` schedule skips padded frames in framewise projections. It keeps all valid frames and restores the lane layout for attention and convolution. It requires Q4 v2 and eight lanes with the first seven cuts between 25 and 30 seconds. Smaller or irregular groups fall back to the standard schedule. The [paired measurements](ultra-compact.md) show higher peak memory on longer inputs. Benchmark with `python3 bench_wide.py "$WAV" "$Q4" --compact --runs 6` after building. Set `FSCRIPT_TEST_Q4` and run `python -m unittest test_wide` in the worker environment to check the frame map, output limits, decoder traces and fallback paths.

For Ultra, `./build.sh` builds the driver and copies the worker and shader. Keep `build/lib/libultra.dylib`, `build/ultra_lanes.py` and `build/ultra.metal` with the CLI. Install uv for the pinned Python 3.12 environment. An explicit `FSCRIPT_PYTHON_BINARY` must provide MLX 0.33.0, NumPy 2.5.5, tokenizers 0.23.3 and huggingface-hub 2.8.0. The first use can download packages and the [pinned Ultra snapshot](https://huggingface.co/moondream/parakeet-ultra/tree/510e6f5a1c4619f39c72b083c091476935734e65). To use local weights, pass `--model-dir DIR` containing config.json, tokenizer.json and model.safetensors. Use the default device, `mlx` or `mps` for lane mode. All select the Metal backend.

Use `./build-metal.sh small.en` and `--model whisper-small.en` for the larger English model. Setup compiles the pinned revision and verifies the requested model by SHA-256 in `build/whisper-models`. For offline setup, set `WHISPER_BLOOD_SOURCE` to a local Git checkout containing that revision, run `./build-metal.sh` with no argument and supply `--model-dir DIR` containing `ggml-base.en.bin` or `ggml-small.en.bin` at runtime. Keep the helper, license and third-party notices together. Both English choices can be saved for Blood file transcription.

Ultra lane mode starts loading the model while FFmpeg fills the first PCM buffer. During inference Blood reads up to one batch ahead, reusing the same buffer and waiting for the current reply before replacing its WAV. Its batch time includes any wait for that read. The command still checks the media process exit status and discards incomplete results on failure.

Lane mode sets its own chunk sizes without overlap. It rejects streaming, explicit chunk/overlap overrides and the Redux and Phonon models. Each JSON chunk covers one batch. Its `batch` field records source-relative lane ends and total decoder time, with `joint_calls` counting Parakeet joint evaluations (zero on Whisper). Ultra records `encoder_seconds` and actual per-lane decision counts in `lane_steps`. Its `joint_calls` includes padding to 16 steps per GPU submission. Whisper boundaries are in 10 ms frames. Chunk ends retain the complete sample duration. All model loads are included in `load_seconds`, including repeated helper starts on long inputs. Use CLI wall time for comparisons including FFmpeg and shutdown.

## Models and desktop

### Optional file models

```sh
./build.sh
./build-tinyasr.sh                     # Rust 1.89+, Git, no model download
./build/fscript models install tinyasr-pt
./build/fscript models set tinyasr-pt
./build/fscript aula.wav --stream --json
./build/fscript talk.wav --model tinyasr-en --text --stdout
./build-metal.sh
./build/fscript models install whisper-base.en
./build/fscript models set whisper-base.en
./build/fscript talk.wav --json --stdout
./build/fscript models reset
```

[TinyASR](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84) runs on CPU in a local Rust helper. Select the spoken language explicitly with `tinyasr-pt`, `tinyasr-en`, `tinyasr-es` or `tinyasr-it`. All four share one INT4 pack and its voice detector (34 MB download). Keep the Apache license with the helper. The worker keeps weights resident across chunks, returning timestamped words to the existing file and JSONL pipelines. For offline use pass `--model-dir` with `en-es-it-pt.tzf` and `silero_vad.onnx`.

`models` only inspects local files. Each optional entry reports its runtime, language, download size in decimal MB, file and batch restrictions, and availability. `unavailable` means the helper needs building. `download` means weights are missing. `installed` means the helper and files are present. Existing `managed` presets retain their first-use setup. `models install NAME` verifies SHA-256 before replacing each asset, without changing preferences. The cache defaults to `~/Library/Application Support/fast-transcript/models`, overridable for these downloads via `FSCRIPT_MODELS_HOME`. The CLI also recognizes existing `build/whisper-models` weights.

`models set` writes a file-only choice in `file_model` alongside the previous general `model` for the release CLI, meetings and dictation. Choosing a general preset clears the file override. Reset clears both. An explicit `--model` wins. A standalone `--model-dir` or `FSCRIPT_MODEL_DIR` still selects the ONNX bundle. Use `FSCRIPT_TEST_TINYASR="$PWD/build/test-models/tinyasr" python3 -m unittest test_cli.Transcription.test_tinyasr` with an extracted pack to test both batch and streaming.

### M1 streaming check

The [six raw trials](file-models-m1.jsonl) use commit `89c00c3` and the same 300.032 s Portuguese WAV. Each trial launches the signed app’s CLI in a fresh process with cached weights. Both engines use the desktop streaming defaults. Wall time covers launch through exit including the JSON file write, excluding downloads, scoring and Swift rendering. The saved text matched the final event for every run. Each model returned identical text across its three runs.

| Model | Median wall | Audio / wall | Word edits | WER |
| --- | ---: | ---: | ---: | ---: |
| TinyASR PT | 5.67 s | 52.94× | 98 | 9.92% |
| Parakeet v3 INT8 | 30.71 s | 9.77× | 88 | 8.91% |

TinyASR had 31 deletions versus 13 for Parakeet. This is one recording with a [988-word human-reviewed Ultra draft](../experiments/transcription_benchmarks/datasets/unified-v2/pt-5min.json). Compare within this table. Earlier lane benchmarks use different chunk boundaries and batching.

To reproduce, select the app’s `Contents/Helpers/fscript` as `$CLI`, install the two models and verify the contiguous WAV with `bench_lanes.verify`. Time the first command through process exit. Run the pair in TinyASR/Parakeet, Parakeet/TinyASR and TinyASR/Parakeet order, setting `$MODEL` to `tinyasr-pt` or `parakeet-v3-int8`.

```sh
"$CLI" --stream --model "$MODEL" --json --output build/result.json -- "$WAV" > build/events.jsonl
python3 score.py ../experiments/transcription_benchmarks/datasets/unified-v2/pt-5min.json < build/result.json
```

### TinyASR and Whisper on the M1

See the [separate Instant STT WebGPU comparison](instant-stt-m1.md) for the same WAVs with both applications on AC power.

[All 24 launches](file-models-m1-extended.jsonl) used the signed Blood app's CLI built from `89c00c3`. The benchmark checkout was `acec14c`. The intervening commit added tests, documentation and data only. The M1 had 16 GiB of RAM and ran macOS 26.2 on battery, with Low Power Mode off at the start. Each row includes UTC start time, power source, both revisions, SHA-256 of the runner and CLI, recording hash, transcript and segment hashes, and timing. This is a separate series from the earlier six runs above.

| WAV | Model | Mode | Wall time, median (range) | Audio / wall | Word edits | WER |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| PT 29:47 | tinyasr-pt | Stream | 26.66 s (26.44–28.86) | 67.06× | — | — |
| PT 29:47 | tinyasr-pt | Batch | 17.90 s (17.79–19.20) | 99.85× | — | — |
| PT 5:00 | tinyasr-pt | Stream | 4.62 s (4.57–4.92) | 64.99× | 98 | 9.92% |
| PT 5:00 | tinyasr-pt | Batch | 3.00 s (2.99–3.29) | 100.10× | 80 | 8.10% |
| TED 18:59 | tinyasr-en | Stream | 16.19 s (16.13–17.69) | 70.34× | 355 | 11.43% |
| TED 18:59 | tinyasr-en | Batch | 12.06 s (12.03–12.52) | 94.48× | 302 | 9.72% |
| TED 18:59 | whisper-base.en | Batch | 8.75 s (8.49–9.03) | 130.24× | 318 | 10.24% |
| TED 18:59 | whisper-small.en | Batch | 26.12 s (25.93–29.63) | 43.62× | 253 | 8.15% |

The TinyASR batch median was about 33% shorter on the full lecture. On the five-minute excerpt it made 18 fewer word edits than streaming. On TED, Whisper base.en finished first and small.en had the fewest edits. TinyASR batch fell between the two on both measures. Each configuration reproduced the same text and timestamps across all three trials.

The Swift app uses streaming for TinyASR and batch for Whisper. To run TinyASR in batch on the CLI, omit `--stream`. The default streaming schedule uses short overlapping chunks for early updates. TinyASR batch uses 120 s chunks with 2 s overlap. Whisper uses its own Metal lane cuts. Compare end-to-end behavior on identical audio. The engines use different internal segmentation.

The runner checked all three original WAV hashes, full input coverage and agreement between final streaming text and saved JSON. For the [later estimated scores and exact text matches](lecture-m1.md), see the v1 comparison. A dash in the original lecture WER column means the run did not score the full recording. Its duration and final chunk establish coverage only. TED uses 3,106 edited caption words. Captions can differ from spoken words.

#### Portuguese reference coverage

The [user review](../experiments/transcription_benchmarks/references/5min-human.json) covers ten confirmed sections ending at 300.032 s. The [historical Ultra result](../experiments/transcription_benchmarks/HISTORICAL.md#human-review-of-the-5-minute-clip-2026-09-30) (24 edits, 2.43%) and [ASR v2 result](../experiments/transcription_benchmarks/runs/2026-09-30-unified-v2/REPORT.md#portuguese-lecture--5m00s-988-reference-words) (40 edits, 4.05%) both use those 988 words with different chunking. The [runner](bench_file_models.py) associates that reference with the 300.032 s excerpt. For the 1,787.58825 s WAV, new runs report `estimated_wer` against the [mixed reference](lecture-m1.md), with the reference text hash. The original timing records are unchanged. A distance from a previous ONNX output measures agreement with that model and should be labeled separately from human-reviewed WER.

For each model, warm the local cache with JFK, then time three fresh processes per configuration in rotating order. Wall time includes model loading, media handling, recognition and JSON delivery through exit. It excludes warmup, downloads, scoring and Swift rendering. Each row reports audio duration divided by its own elapsed time. Use the [runner](bench_file_models.py) from `blood/` after building the app. Point `$KIT` at the directory containing the three WAVs and `$BUILD_COMMIT` at the revision used for that app. Set `FSCRIPT_MODELS_HOME` if using a dedicated model cache.

```sh
CLI="../target/desktop/Fast Transcript Blood.app/Contents/Helpers/fscript"
for name in tinyasr-pt whisper-base.en whisper-small.en; do
    "$CLI" models install "$name"
done
python3 bench_file_models.py "$KIT" --build-commit "$BUILD_COMMIT" > build/file-models-replay.jsonl
```

### Shared models

`fscript models --json` lists the native and SDK models. The Blood CLI reads the same saved choice as the release. Select `--model onnx`, `--model ultra`, `--model redux` or `--model phonon` per invocation. `models set NAME` and `models reset` update the shared preference. Use `FSCRIPT_CONFIG_FILE` to isolate tests. Photon and Phonon use the existing [Python worker](../src/python_worker.py), copied next to the binary by the build. They can reuse the pinned local SDK environments, accept `FSCRIPT_PYTHON_BINARY`, or invoke uv. The worker stays loaded for the job. SDK segment timestamps are interpolated across words for stitching. These estimates are less precise than native word onsets.

Install full Xcode for the SwiftUI compiler plugins. Build the desktop app with `./desktop.sh`. It creates an ad-hoc signed local app at `../target/desktop/Fast Transcript Blood.app`. Quit any running release copy first. Both apps use the same single-instance lock and settings. The native Swift model menu groups general, installed, downloadable and unavailable choices using the CLI catalog. Choose a language under **Download & use · files only** to install and select it. Installation errors leave the previous selection in place. The app includes both helpers and their notices, without bundling model weights. TinyASR streams updates. Whisper displays the saved result at completion. Both support source ranges and exports. This is a local Blood build feature. The release app still reads the original catalog. For a standalone CLI with the same platform services, run `./build.sh --with-platform`. This also builds the Rust executable as a separately named companion.

## Verification

```sh
blood check
blood lint
blood test
python3 test_cli.py -v
FSCRIPT_TEST_METAL_MODELS="$PWD/build/whisper-models" python3 test_cli.py -v  # after build-metal.sh base.en
FSCRIPT_TEST_ULTRA="$ULTRA_DIR" python3 test_cli.py -v  # local Ultra snapshot
./verify_desktop.sh  # after desktop.sh
# Optional Swift end-to-end test with tinyasr-en and whisper-base.en already installed
FSCRIPT_BLOOD_TEST_CLI="$PWD/../target/desktop/Fast Transcript Blood.app/Contents/Helpers/fscript" \
FSCRIPT_BLOOD_TEST_CLIP="$PWD/../tests/fixtures/jfk.wav" \
FSCRIPT_MODELS_HOME="$HOME/Library/Application Support/fast-transcript/models" \
swift test --package-path ../desktop --scratch-path ../target/desktop-build --filter ModelSelectionTests
python3 bench.py ../experiments/transcription_benchmarks/audio/audio_5min_16k_mono.wav --rust ../target/release/fscript
```

[Recorded run data](bench.json) on one Apple M5 Max using the same 300.032 s Portuguese mono WAV, CPU Parakeet v3 INT8, 120 s chunks, 2 s overlap, JSON stdout, and diarization off. Three alternating fresh-process runs per CLI. Each raw chunk text matched across builds. This checks decoder agreement, not word accuracy or identical sentence boundaries.

| Build | Median CLI wall | Median model load | Median inference | Audio / wall |
| --- | ---: | ---: | ---: | ---: |
| Blood | 28.11 s | 2.39 s | 25.55 s | 10.67× |
| Rust release | 36.63 s | 2.18 s | 33.29 s | 8.19× |

Independent column medians. The timer includes launch, cached model loading, input, recognition, output and shutdown. Compilation and downloads are excluded. Inference covers all three chunks, including overlap, with one model load per process. No separate warm benchmark. System load varied. The builds use different runtime versions, thread settings and PCM preparation. The Blood build uses 10 encoder threads and one decoder thread. Treat these as local measurements only.

## Compatibility limits

The Rust platform companion handles recording, meetings, calls, calendars, permissions, notes, agents, clipboard and Markdown exports, and offline manuals. The Blood executable dispatches those commands via process replacement. A standalone native build works without that companion for file transcription, streaming, model selection and export. The Swift UI remains Swift.

This branch targets macOS on Apple silicon. It does not replace the release packaging. URL input uses local inference without checking for hosted captions. Use an extracted directory for custom ONNX weights with the same v3 vocabulary. Custom model URLs, some legacy aliases, and exact parity with release diagnostics and cleanup are outside the current port. The model and media caches, downloaded packages, and compiled binaries are excluded from Git.
