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

## Models and desktop

`fscript models --json` lists the native and SDK models. The Blood CLI reads the same saved choice as the release. Select `--model onnx`, `--model ultra`, `--model redux` or `--model phonon` per invocation. `models set NAME` and `models reset` update the shared preference. Use `FSCRIPT_CONFIG_FILE` to isolate tests. Photon and Phonon use the existing [Python worker](../src/python_worker.py), copied next to the binary by the build. They can reuse the pinned local SDK environments, accept `FSCRIPT_PYTHON_BINARY`, or invoke uv. The worker stays loaded for the job. SDK segment timestamps are interpolated across words for stitching. These estimates are less precise than native word onsets.

Install full Xcode for the SwiftUI compiler plugins. Build the desktop app with `./desktop.sh`. It creates an ad-hoc signed local app at `../target/desktop/Fast Transcript Blood.app`. Quit any running release copy first. Both apps use the same single-instance lock and settings. The existing Swift interface calls the Blood executable for transcription, streaming, model settings and file exports. For a standalone CLI with the same platform services, run `./build.sh --with-platform`. This also builds the Rust executable as a separately named companion.

## Verification

```sh
blood check
blood lint
blood test
python3 test_cli.py -v
./verify_desktop.sh  # after desktop.sh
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
