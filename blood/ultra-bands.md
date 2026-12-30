# Four bands of relative position scores

This experiment keeps every attention key. The stock encoder scores all `2t-1` offsets for each query, then selects `t` consecutive offsets. For queries starting at row `i` the first offset is `t-1-i`. A group of `u` queries therefore needs only `t+u-1` offsets in total. The [opt-in worker](ultra_lanes.py) splits queries into four groups of width `ceil(t/4)`, reverses the order of the relative windows, and uses MLX to project them together. The Metal kernel selects the correct offset for each original key and masks invalid keys. Padding the queries at the end and relative positions at the beginning keeps the original offsets even when the last group is short.

At 376 frames the last dimension of the score tensor shrinks from 751 to 469. This does not predict the peak footprint. The input windows can require extra copies, the allocation cache can retain buffers and the peak can occur elsewhere. The [compact path](ultra-compact.md) still handles the other projections. It has the same eight-lane entry conditions and the same fallback to the standard schedule. No change to model weights, time resolution, chunking, decoder, cleanup or defaults.

An earlier local prototype accumulated the matrix product directly in a Metal SIMD group. It changed 6,659 mask values in the first TED layer and two decoder traces on the reviewed Portuguese excerpt on M5 Max. That implementation was discarded.

## Reproduce

Use the [Q4 v2 setup](ultra-compact.md#reproduce) with the model packed on the device being measured. Record the chip and the local weight hash. Run in the Blood directory with a warm download cache. In a normal CLI invocation, only `FSCRIPT_ULTRA_WIDE=bands` opts into this path. The benchmark runner sets the variable for each trial.

```sh
set -eu
./build.sh
export FSCRIPT_TEST_Q4="$Q4" UV_OFFLINE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
unset FSCRIPT_ULTRA_PARALLEL_LOAD FSCRIPT_ULTRA_WIDE FSCRIPT_PYTHON_BINARY
suite=../experiments/transcription_benchmarks/datasets/unified-v2
run_mlx() {
  uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python "$@"
}
run_mlx -m unittest test_wide
python3 bench_wide.py "$TED" "$Q4" --bands --runs 6 --manifest "$suite/en-ted-ken-robinson.json"
python3 bench_wide.py "$LECTURE" "$Q4" --bands --runs 6
python3 bench_wide.py "$PT" "$Q4" --bands --runs 6 --manifest "$suite/pt-5min.json"
python3 bench_wide.py "$LIBRI" "$Q4" --bands --runs 6 --manifest "$suite/en-librispeech-50.json"
python3 bench_wide.py "$SHORT" "$Q4" --bands --runs 6 --manifest "$suite/pt-15s.json"
run_mlx bench_wide.py "$PT" "$Q4" --bands --resident --runs 8 --manifest "$suite/pt-5min.json"
run_mlx bench_wide.py "$TED" "$Q4" --bands --resident --runs 8 --manifest "$suite/en-ted-ken-robinson.json"
```

The [tests](test_wide.py) compare the projected masks against full matrix products for all four length remainders and check real-model features, lane lengths and decoder traces. The [runner](bench_wide.py) compares fresh processes for stock, compact and bands in all six orders. Resident checks compare stock and bands directly. A device that changes valid features or transcript output should keep the control. Use the original [M1 controls](ultra-m1/README.md) on that chip and keep its results separate.
