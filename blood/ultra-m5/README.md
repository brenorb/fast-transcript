# Matched M5 Max measurements

See [fscript 0.1.0 and Ultra Q4 on the same lecture](history.md) for the historical CLI replay.

For the [balanced session with Whisper.blood](paired.md), see [68 CLI launches](paired.jsonl) and [64 resident checks](paired-resident.jsonl). Both chips used the same runner and model schedules. Compare timings within each chip.

For the earlier build, see the [M5 Max results](results.md) and [paired trials](ab.jsonl).

Use the [M1 setup](../ultra-m1/README.md) and Blood 0.0.26. Run the scripts from blood/ with Python 3.12 and the pinned MLX environment. The measured revision is [1a7dfef](https://github.com/brenorb/fast-transcript/commit/1a7dfef8fb96a6a536a4e82e8cb0cea795602425). Build a separate archive so the shipped Whisper protocol and Ultra worker stay unchanged.

```sh
scratch=$(mktemp -d)
git -C .. archive 1a7dfef8fb96a6a536a4e82e8cb0cea795602425 blood src/python_worker.py tests/fixtures/jfk.wav | tar -xf - -C "$scratch"
cp ultra-m5/metal_main.blood.in "$scratch/blood/"
(cd "$scratch/blood" && ./build-metal.sh base.en && ./build.sh)
build="$scratch/blood/build"
export UV_OFFLINE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 PYTHONDONTWRITEBYTECODE=1
python3 ultra-m5/matched.py "$build" "$TED" --whisper "$build/whisper-models/ggml-base.en.bin" > "$scratch/whisper.jsonl"
for input in "$TED" "$LECTURE" "$PT"; do
    python3 ultra-m5/matched.py "$build" "$input" --fp16 "$ULTRA_DIR" --q4 "$Q4" >> "$scratch/ab.jsonl"
done
for precision in fp16 q4; do
    weights="$ULTRA_DIR"
    if [ "$precision" = q4 ]; then weights="$Q4"; fi
    uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python ultra-m5/stages.py "$build" "$TED" "$weights" "$precision" >> "$scratch/stages.jsonl"
done
```

Set TED, LECTURE and PT to the joined TED WAV, the recovered lecture and the reviewed Portuguese five-minute clip. Set ULTRA_DIR and Q4 to the [pinned snapshot and packed v2 directory](../ultra.md#experimental-compact-ultra-weights). Populate the package cache before going offline. The Whisper probe runs the helper directly after a JFK warmup. It exposes the encode timer, which includes cross-attention cache preparation and excludes mel features. Its wall time excludes the fscript parent and FFmpeg.

The full CLI trials warm each mode on JFK first. Odd rounds use FP16 stock, FP16 batch8, Q4 stock, Q4 cache128. Even rounds reverse the order. Only the isolated workers change, and each must match the recorded M1 worker SHA-256. The `match_text` and `match_segments` fields compare against the historical M5 Max outputs. For another chip compare each candidate with the same precision's local control and the [M1 trials](../ultra-m1/trials.jsonl) where applicable. Never infer accuracy on the full lecture from a matching hash.

The resident probe times the same eight verified TED lanes with one warmup and three measured pairs. It alternates normal and synchronized execution on one loaded model, checking encoder bytes and decoder decisions within each precision. A stage barrier can add overhead. Use the normal timing for total latency. The feed-forward stages include normalization, activation and residual work.
