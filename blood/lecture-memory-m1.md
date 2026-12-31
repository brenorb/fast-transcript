# Process memory on Apple M1 · 2026-12-30

## Full lecture · fresh CLI processes

One 16 GiB M1, macOS 26.2, built at [1e8ecf4](https://github.com/brenorb/fast-transcript/commit/1e8ecf4b36a44ece60e73ea61cd085fbd479f92f). The runner recorded battery power at both ends of each command. All [nine observations](lecture-memory-m1.jsonl) used the same executable, WAV, stdout JSON, local weights, sampler and no diarization. Model loading, audio handling, inference, output and exit are inside wall time. Each model occupied each run position once. A separate JFK invocation per model primed the caches and is excluded.

| Engine | Median wall | Real time | Median peak MiB | Peak range MiB | Estimated WER |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ultra FP16 · 8 lanes | 21.039 s | 84.96× | 2,091.9 | 2,086.6–2,097.9 | 3.22% |
| TinyASR PT · CPU batch | 21.557 s | 82.92× | 408.6 | 397.4–410.6 | 7.78% |
| Ultra Q4 compact · 8 lanes | 22.748 s | 78.58× | 496.3 | 489.4–522.6 | 3.74% |

TinyASR used about 80% less peak memory than FP16 and 18% less than Q4 compact. Its 0.52 s median gap to FP16 is smaller than the observed variation. TinyASR uses its native 120 s chunks with 2 s overlap. The Ultra decoder runs eight lanes. This measures the complete file pipelines.

The [Darwin sampler](bench_footprint.c) sums physical footprint across the process tree at each sample. The peak is the largest simultaneous sum in a run. Values in the table are the medians of those peaks in MiB. Sampling can miss brief spikes and some GPU allocations. Do not add RSS, model file size or GPU counters to this figure.

The reference is the [mixed 5,877-word reconstruction](lecture-m1.md). Each new transcript matched the corresponding previous output and audio by SHA-256. The first five minutes have human review. Ultra supplied the original draft, which may favor it.

### Reproduction

Build the CLI with TinyASR and compile the sampler with `clang -O2 bench_footprint.c -o build/footprint`. From this directory, run the following for each model with a new stats path for every invocation. Rotate the order left by one position for each of three rounds.

```sh
build/footprint "$STATS" build/fscript "$WAV" --model tinyasr-pt --json --quiet -D --stdout --model-dir "$TINY"
FSCRIPT_ULTRA_WIDE=0 build/footprint "$STATS_FP" build/fscript "$WAV" --model ultra --json --quiet -D --stdout --model-dir "$FP16" --lanes 8
FSCRIPT_ULTRA_WIDE=compact build/footprint "$STATS_Q4" build/fscript "$WAV" --model ultra --json --quiet -D --stdout --model-dir "$Q4" --lanes 8
```

Time each sampler process through exit while consuming stdout. Verify the final chunk ends at 1787.58825 s. Use the recorded text hashes to join scores. The raw observations preserve the sampler source hash from before the optional browser mode was added.

## Instant STT · dedicated Chrome session

Three trials per file in one open Chrome 159 session on battery. [Raw samples per run](instant-memory-m1.jsonl) match the audio and output hashes from the [original browser series](instant-stt-m1.md) at `b44c8b2`. The verified web bundle and PT weights were served from memory on localhost. The page used WebGPU. Wall time runs from the file change event until the final text appears, including speaker analysis. It excludes browser startup and export.

| Recording | Model | Wall | Real time | Before MiB | Peak MiB | Increase MiB | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PT 29:47 | TinyASR | 8.877 s | 201.38× | 582.2 | 2,597.6 | 2,015.4 | 8.66% estimated |
| PT 5:00 | TinyASR | 1.936 s | 155.00× | 571.1 | 2,309.9 | 1,739.3 | 8.20% |
| TED 18:59 | GigaAM v4 INT4 | 11.028 s | 103.29× | 582.1 | 2,236.7 | 1,650.2 | 10.17% |

Run the [browser benchmark](bench_instant_stt.cjs) with `FSCRIPT_FOOTPRINT` set to the absolute path of the compiled sampler. Exclude the two trial-zero warmups. The first sample before file selection covers Chrome and its descendants, including the renderer and GPU process. Stop after the page signals completion, before export. The asset server and Playwright controller are outside the browser tree. Each column uses its own median. Increase is the median of paired peak minus baseline values. It includes page activity and audio handling and cannot isolate model weights.

## Single runs · CLI

[One run per setting](lecture-memory-controls-m1.jsonl) on battery, sequentially, outside the rotation above. Time includes process launch, model loading, audio handling, transcription and output through exit. Every row matched the corresponding original audio and text hashes. Only the full lecture uses estimated WER. PT 5:00 uses the human review and TED uses subtitles.

| Recording | Engine | Revision | Wall | Real time | Peak MiB | WER |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| PT 29:47 | TinyASR streaming | `1e8ecf4` | 28.776 s | 62.12× | 164.5 | 8.61% |
| PT 29:47 | Parakeet ONNX INT8 · 4 lanes | `1a7dfef` | 132.141 s | 13.53× | 1,290.3 | 6.24% |
| PT 5:00 | TinyASR batch | `1e8ecf4` | 4.080 s | 73.54× | 227.2 | 8.10% |
| PT 5:00 | TinyASR streaming | `1e8ecf4` | 4.740 s | 63.30× | 155.3 | 9.92% |
| PT 5:00 | Parakeet ONNX streaming | `1e8ecf4` | 28.018 s | 10.71× | 1,224.3 | 8.91% |
| TED 18:59 | TinyASR batch | `1e8ecf4` | 12.389 s | 91.94× | 309.9 | 9.72% |
| TED 18:59 | TinyASR streaming | `1e8ecf4` | 16.889 s | 67.44× | 177.8 | 11.43% |

Start the CLI under the same sampler with `--quiet --json -D`. Use `--stdout` for batch, or `--stream --output result.json` and consume the events for streaming. Check that the final event matches the file and the last chunk reaches the end of the WAV. TinyASR uses `--model tinyasr-pt` or `--model tinyasr-en` with the same local multilingual pack. ONNX uses `--model onnx` with `--lanes 4` on the lecture only.

## Single run · helper only

TinyASR continuous PT on the lecture at `1e8ecf4` took **22.274 s (80.25×)** and peaked at **494.7 MiB**, with 7.67% estimated WER. Launch `fscript-tinyasr "$TINY" pt` under the sampler, pass a single JSON line with the full WAV path in `audio_path`, close stdin and time through exit. This measures the helper alone. It omits the main CLI and its chunking pipeline.
