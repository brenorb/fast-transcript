# Instant STT and Fast Transcript on Apple M1

On the 29:47 Portuguese lecture, [Instant STT](https://github.com/pfrankov/instant-stt/tree/b44c8b2cc3792728de4a194ac437c9c44986b64b) finished in **8.54 s** via WebGPU. The first text appeared in **0.51 s**. The two applications used the same Portuguese checkpoint. They measured different operations, so a speedup ratio between these series would be misleading. For separate reruns with memory sampling, see [M1 process memory](lecture-memory-m1.md).

## Browser · file selection through completed text

Three-run medians at `b44c8b2`. Chrome was open with a cached page and models. The measurement includes speaker analysis and excludes export.

| Recording | App and model | Elapsed | Audio / elapsed | Word edits | WER |
| --- | --- | ---: | ---: | ---: | ---: |
| PT 29:47 | Instant STT · TinyASR | 8.54 s | 209.39× | — | — |
| PT 5:00 | Instant STT · TinyASR | 1.77 s | 169.60× | 81 | 8.20% |
| TED 18:59 | Instant STT · GigaAM v4 INT4 | 10.57 s | 107.80× | 316 | 10.17% |

## Native CLI · process launch through exit

Three-run medians at `89c00c3`. Each run started a new process and included model loading and JSON delivery.

| Recording | App and model | Elapsed | Audio / elapsed | Word edits | WER |
| --- | --- | ---: | ---: | ---: | ---: |
| PT 29:47 | Fast Transcript · tinyasr-pt | 19.02 s | 93.98× | — | — |
| PT 5:00 | Fast Transcript · tinyasr-pt | 3.06 s | 98.21× | 80 | 8.10% |
| TED 18:59 | Fast Transcript · whisper-base.en | 9.03 s | 126.20× | 318 | 10.24% |
| TED 18:59 | Fast Transcript · tinyasr-en | 12.84 s | 88.73× | 302 | 9.72% |

## Timing details

The [nine browser records](instant-stt-m1.jsonl) include the site's separate active-model counter. It showed 219× for the lecture (8.17 s), 210× for the excerpt (1.43 s) and 113× for TED (10.07 s). The browser table uses elapsed time. First text appeared after 0.59 s on the excerpt and 0.51 s on TED. The [12 native controls](instant-controls-m1.jsonl) use the signed app's CLI in batch mode on AC power. The separate [streaming and battery results](README.md#tinyasr-and-whisper-on-the-m1) have different settings.

All runs used the same three WAV hashes on a 16 GiB M1, macOS 26.2. The [browser](https://github.com/pfrankov/instant-stt/blob/b44c8b2cc3792728de4a194ac437c9c44986b64b/docs/benchmarks.md) was Chrome 159.0.8154.113 on an Apple Metal 3 hardware adapter with shader-f16. The Portuguese pack matched the native build byte for byte (uncompressed SHA-256 `93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3`). English used GigaAM v4 INT4. The first pass included the default speaker pipeline, without Improve. Timing started on the file input's change event and ended at the completed result in the DOM. File selection, TXT export and scoring were outside the timer. Native timing runs from launch to exit, including JSON output. All three repeats per configuration had identical text hashes.

The [scorer](score.py) uses the 988-word human-reviewed Portuguese excerpt and 3,106 edited TED caption words. Browser text comes from the TXT export with timestamp prefixes and speaker labels removed. This run used the [reviewed Portuguese reference](README.md#portuguese-reference-coverage) for the five-minute WAV only. The full lecture was timed without a matching reference configured. See the [later v1 comparison](lecture-m1.md) for estimated scores from matching output hashes. Its final browser paragraph starts at 29:25, which identifies the paragraph start only.

## Replay

Use the official [automatic ZIP](https://pfrankov.github.io/instant-stt/instant-stt.zip) only if its SHA-256 matches `943cf5dc51303a341ec87d813df7b20fa44fd9dfcae3745304d4ce1f79eaf104`. Serve its dist directory locally using the project's `node scripts/serve.mjs`. Point `INSTANT_URL` to that server on 127.0.0.1 and `KIT` to the three WAVs. Point `PT_ARCHIVE` to [the Portuguese TinyASR archive](https://raw.githubusercontent.com/dkaraush/tinyasr/ded454fb883c967cbb970a866170ada4b7f85fc9/models/en-es-it-pt.tzf.gz). From the Fast Transcript root with Node, Chrome, FFmpeg and Playwright available, run the following.

```sh
mkdir -p target/instant-bench
ffmpeg -v error -i "$KIT/pt-5min.wav" -t 20 -c:a pcm_s16le target/instant-bench/warmpt.wav
node blood/bench_instant_stt.cjs > target/instant-bench/times.jsonl
```

The [browser runner](bench_instant_stt.cjs) blocks remote transfers and supplies the verified local Portuguese pack. Trial zero warms each language. It writes local transcripts in the ignored target directory. Use the first-pass text with the unified-v2 manifests as in `score.py`. For the native controls, run [bench_file_models.py](bench_file_models.py) with the same kit and `--build-commit`. The measured app was built at `89c00c3`. For the exact control order, set `CASES` to the lecture with TinyASR PT, TED with Whisper base.en, the short excerpt with TinyASR PT and TED with TinyASR EN, all with streaming disabled. The runner rotates that list by three positions each round.
