# Parakeet Ultra with eight GPU lanes

See the [current memory, speed and accuracy comparison](ultra-memory.md) for the bounded encoder and compact weights. The original speed experiment below predates these changes.

On the same English talk, Ultra with eight lanes took **2.27 s** and Whisper.blood base.en took **3.33 s**. Ultra was 1.47× faster and made 14 fewer word errors against the edited captions. The standard Ultra SDK made 33 fewer errors than eight-lane Ultra, and small.en made the fewest. With the same quiet cuts and MLX encoder implementation, moving from one to eight lanes accelerated the English command 1.68× and the decoder stage 4.81×. Changing the batch dimension can change a borderline token through FP16 rounding.

For the full [Cozinha de Pedra lecture](https://www.youtube.com/watch?v=QSdh8Gj0mEg), eight lanes took **6.36 s** against **29.47 s** for the SDK in the same series. That 4.63× gain includes changing runtimes, segmentation, encoder and decoder. With the new runtime fixed, batching reduced wall time from 8.73 s to 6.36 s. We decoded all 28,601,412 samples in 66 pieces, with 12,412 token/duration decisions over 1,952 joint calls. All eight rows were live for 1,296 calls. The last segment ended at 1,783.67 s. The source runs for 1,787.58825 s. It was recovered from YouTube and differs by about 47 ms from the historical WAV duration. The older [M1 README measurement](../README.md#release-version) used different hardware and software.

## Bounded encoder storage

These historical results used [8380b78](https://github.com/brenorb/fast-transcript/commit/8380b7831f4318bd5b1084f6a17bb7000c0efe74). On long recordings, variable sequence lengths left different sizes of reusable buffers in the MLX cache. The decoder already used fixed storage for its weights and state. The main excess came from the encoder and the allocator.

The [upstream encoder](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/encoder.blood#L42-L78) allocates a workspace for a single window. Its [lane loop](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/lanes.blood#L100-L128) reuses this workspace across windows and preserves each decoder state. Ultra now stages at most four pieces through the encoder at once. It evaluates large intermediate results before queuing more layers, then sends all rows to the original shared decoder. The worker fuses the first 3×3 convolution, masking, ReLU and the following stride-two depthwise convolution in a single Metal kernel. The intermediate 256 channels stay in registers. The second product rounds to FP16 before FP32 accumulation to match the pinned MLX depthwise operator. The [differential test](test_ultra_memory.py) compares each output element, including uneven lengths and borders.

The dedicated FP16 worker targets 128 MiB of idle MLX buffers. This excludes active tensors, native Metal allocations and process overhead.

Run the [memory regression](test_ultra_memory.py) with the same environment as the decoder check below. Use the TED or Portuguese five-minute WAV, model directory and matching manifest. The test repeats the full batch after varying the number of rows and checks decisions, valid lengths and MLX high-water marks.

## Experimental compact Ultra weights

Create a separate directory once using the same pinned MLX environment. The converter writes an additional 392 MiB of weights and leaves the original snapshot intact. Use the result only with the Blood lane worker. The standard Photon SDK expects the original snapshot.

```sh
uv run --no-project --python 3.12 --with mlx==0.33.0 python pack_ultra.py "$ULTRA_DIR" build/ultra-q4-v2
./build/fscript "$TED" --model ultra --model-dir build/ultra-q4-v2 --lanes 8 -D --json --stdout
```

The [converter](pack_ultra.py) packs eight projections per Conformer layer with affine 4-bit groups of 64 weights. Relative positions, the audio front end and the recurrent decoder retain their precision. The converter also evaluates the relative position projections for all 775 offsets supported by the encoder. Each shorter sequence uses a centered slice. The worker maps the packed safetensors file privately and passes it to Metal through MLX's DLPack interface. It uses a 32 MiB idle cache and overlaps CPU graph construction with one GPU block at a time. Clean file-backed pages can be evicted, so process footprint and total Metal allocations tell different stories. Leave the source directory intact during inference. The worker still accepts Q4 v1 directories created with the earlier converter and retains their 48 MiB cache setting. Q4 can change recognized words, punctuation and timing. Keep it experimental. Converting a snapshot adds setup work and the converter itself loads the source weights. Conversion time and peak memory are outside the inference measurements.

## Fresh CLI runs on Apple M5 Max

[All 33 trials](ultra.jsonl) include audio and transcript hashes. Each column shows its own median over three separate CLI launches with rotating order. Times are in seconds. Speed divides recording duration by command wall time. The full range shows variation under other system activity. The 5-minute and full-length Portuguese runs were separate jobs. The English-only models ran on the TED talk.

| Recording | Model | Lanes | Wall | Wall range | Speed | Load | Transcribe | Encoder | Decoder | Errors | WER |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| PT 29:47 | Ultra SDK | default | 29.47 | 26.49–33.19 | 60.7× | 2.100 | 24.702 | — | — | — | — |
| PT 29:47 | Ultra Metal | 1 | 8.73 | 8.32–9.37 | 204.8× | 0.271 | 6.270 | 2.934 | 1.938 | — | — |
| PT 29:47 | Ultra Metal | 8 | 6.36 | 5.66–6.45 | 280.9× | 0.316 | 3.111 | 2.032 | 0.730 | — | — |
| EN 18:59 | Ultra SDK | default | 15.66 | 15.47–16.02 | 72.8× | 1.917 | 12.356 | — | — | 271 | 8.73% |
| EN 18:59 | Ultra Metal | 1 | 3.83 | 3.55–4.39 | 297.7× | 0.144 | 3.023 | 1.586 | 0.856 | 303 | 9.76% |
| EN 18:59 | Ultra Metal | 8 | 2.27 | 1.97–2.28 | 501.6× | 0.133 | 1.262 | 0.976 | 0.178 | 304 | 9.79% |
| EN 18:59 | Whisper base.en | 8 | 3.33 | 3.18–3.72 | 341.9× | 0.113 | 2.850 | — | 1.899 | 318 | 10.24% |
| EN 18:59 | Whisper small.en | 8 | 9.39 | 9.01–9.59 | 121.4× | 0.171 | 8.846 | — | 4.676 | 251 | 8.08% |
| PT 5:00 | Ultra SDK | default | 7.57 | 7.53–7.78 | 39.6× | 2.150 | 3.733 | — | — | 26 | 2.63% |
| PT 5:00 | Ultra Metal | 1 | 1.86 | 1.39–2.47 | 161.7× | 0.281 | 0.728 | 0.394 | 0.175 | 41 | 4.15% |
| PT 5:00 | Ultra Metal | 8 | 1.22 | 1.20–1.69 | 246.2× | 0.235 | 0.334 | 0.246 | 0.044 | 40 | 4.05% |

Wall time includes process startup, runtime selection, local model loading, FFmpeg, inference, JSON output and shutdown. All trials used cached packages and weights, disabled diarization and ran sequentially. Download, build, reference verification and scoring are outside the timer. Load measures the worker’s own model setup. Transcribe includes the timed batch processing. The encoder and decoder are subsets of that counter, and only available where instrumented. Runtime startup and media handling can take appreciable time outside the model counters. For end-to-end comparisons use Wall. An em dash means unmeasured.

The [runner](bench_ultra.py) checks each partition against the manifest hashes where available. The [TED reference](../experiments/transcription_benchmarks/datasets/unified-v2/en-ted-ken-robinson.json) contains 3,106 words from edited captions. The [Portuguese reference](../experiments/transcription_benchmarks/datasets/unified-v2/pt-5min.json) has 988 words from a human-reviewed Ultra draft. Word error rate divides word edit distance by reference length after lowercasing, removing Unicode punctuation and splitting on whitespace. This leaves punctuation and timestamp accuracy unscored. There is no reviewed full-lecture transcript. The trials cover local files. Live meetings, dictation and speaker recognition were outside this comparison.

## Warm decoder control

The [decoder check](bench_ultra_decode.py) encodes the first eight verified pieces once per recording, keeps both decoders loaded and alternates their order over ten trials after warmup. Each single-lane trial calls the decoder eight times. Each eight-lane trial uses one call. The timer includes validation, buffer copies, GPU execution and reading decisions. It excludes the encoder, model startup, token-to-word conversion and CLI. The two configurations matched for every token and duration. A three-row tail and a reversed batch also matched. [Individual timings](ultra-warm.jsonl) show variation under load.

| Audio | Duration | Decisions | Serial median | Eight-lane median | Speedup |
| --- | ---: | ---: | ---: | ---: | ---: |
| en-ted-ken-robinson | 220.86 s | 1,269 | 183.2 ms | 33.5 ms | 5.48× |
| pt-5min | 213.85 s | 1,469 | 171.9 ms | 30.9 ms | 5.56× |

An independent check on the same TED encoder tensor compared the Metal trace to the FP16 Kestrel 0.8.1 batch decoder on MPS. All 1,269 decisions matched. This isolates the decoder from encoder rounding and segmentation changes. In the Portuguese comparison, eight-lane Ultra made 40 errors in the reviewed five minutes versus 26 for the SDK. Use the standard SDK when that quality difference matters.

## What changed

The decoder follows the eight-row idea in [Hemant’s Metal kernel](https://github.com/Heman10x-NGU/whisper.blood/blob/504c2b633eeab9fbd8d55aac74b3d63343b93179/src/kernels/matmul_dec.metal). Ultra uses two recurrent layers and a token-and-duration output head. [shared_linear](ultra.metal) assigns an output row to a SIMD group. Each thread loads four FP16 weights, reuses them across all lane inputs and reduces FP32 partial sums. This runs on both LSTM layers, the prediction projection and the joint head. Eight independent states stay on the GPU. A blank advances by at least one frame, a zero-duration word piece can reuse a frame, and a finished row stops committing decisions. The driver checks for completion every 16 steps and fails if a lane exhausts the model’s step budget.

Blood passes sample offsets and a mono WAV to a resident local worker. The worker uses MLX to run the log-mel front end and 24 FastConformer blocks with length masks and shared relative position projections. It runs the [Metal driver](ultra.mm) on the resulting frames, reconstructs word times from 80 ms duration units and returns words in input order. Blood keeps source offsets, segment assembly and exports. The implementation uses the pinned Ultra weights with greedy decoding. It bypasses Photon long-form segmentation and VAD. Short independent pieces can lose context, especially near a cut. The mode stays opt-in for file and URL batch transcription.

## Reproduce on Apple silicon

Run from the Blood directory with local 16 kHz mono WAVs. Set ULTRA_DIR to the pinned model snapshot, TED to the contiguous talk and LECTURE to the recovered Cozinha de Pedra audio. Set up the CLI and both English helpers as described in the [build instructions](README.md). Cache the SDK, MLX packages and weights before measuring.

```sh
suite=../experiments/transcription_benchmarks/datasets/unified-v2
pt=../experiments/transcription_benchmarks/audio/audio_5min_16k_mono.wav
export HF_HUB_OFFLINE=1 UV_OFFLINE=1 TRANSFORMERS_OFFLINE=1
python3 bench_ultra.py "$TED" "$ULTRA_DIR" --manifest "$suite/en-ted-ken-robinson.json"
python3 bench_ultra.py "$LECTURE" "$ULTRA_DIR"
python3 bench_ultra.py "$pt" "$ULTRA_DIR" --manifest "$suite/pt-5min.json"
uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 \
  --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 \
  python bench_ultra_decode.py "$TED" "$ULTRA_DIR" "$suite/en-ted-ken-robinson.json"
```
