# Core ML encoder probe on Apple M5 Max

Keep the existing MLX worker. In this experiment a faster encoder on long recordings also increased memory and changed a word in the Portuguese lecture. The reviewed five minutes passed both hash checks but took longer. No M1 inference was performed in this series. The [original M1 comparison](../ultra-m1/README.md) stands.

## Why try a different backend?

On the M1, [Q4 took 14.85 s on TED compared with 8.48 s for base.en](../ultra-m1/encoder.md). Closing the 6.36 s gap at the same overhead would require about 46% less encoder time. The two feed-forward networks took about 54% of the instrumented encoder time on the first eight pieces. Optimizing only those networks would require eliminating roughly 85% of their time if the profile were representative. Synchronization changes stage timing, so this is an estimate for prioritizing work.

The [converter](convert.py) groups all 24 Conformer blocks into six Core ML graphs, four layers each. This lets the backend combine operations across layers. The [packer](pack.py) expands the original Q4 weights to FP16 and takes the centered 751 relative offsets from the local packed model. The CPU and GPU configuration runs the graphs with fixed dimensions of four lanes by 376 frames and explicit key and convolution padding masks. The [temporary worker](worker.py) delegates groups with fewer than four lanes or lengths outside 313–376 frames to MLX. It retains the original audio front end, final projection, eight-lane Metal decoder and segment assembly. Only the [benchmark](bench.py) stages a copy and loads the [native bridge](bridge.mm). Normal fscript installations do not load it.

## Fresh CLI launches

[36 runs](trials.jsonl) on macOS 27.0.1, Apple M5 Max, 2026-12-30. Both arms use [the same CLI](https://github.com/brenorb/fast-transcript/commit/39af6273479e2ab29ef04b671837e44cb48c681c) with local weights and no diarization. Six rounds reverse order on even rounds. Each column gives its own median except the range and paired wins over Q4. Wall time includes the process sampler, startup, loading, audio handling, inference, JSON output and teardown. Setup, graph conversion, compilation and scoring are excluded. Caches were populated during pilot runs. These are fresh processes with warm system caches. System load varied, particularly at the start of TED. Do not compare wall times with another series as if they were paired.

| Recording | Mode | Wall s | Range s | Wins | Speed | Load s | Encoder s | Decoder s | CPU s | Peak MiB | RSS MiB | Edits (WER) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| TED | q4 | 2.311 | 1.460–2.521 | — | 492.9× | 0.102 | 1.804 | 0.179 | 0.644 | 579.1 | 313.9 | 285 (9.18%) |
| TED | coreml | 1.881 | 1.339–1.945 | 5/6 | 605.5× | 0.253 | 1.247 | 0.155 | 0.632 | 1028.5 | 1536.8 | 284 (9.14%) |
| Portuguese 5 min | q4 | 0.706 | 0.661–0.737 | — | 425.0× | 0.105 | 0.399 | 0.042 | 0.223 | 519.2 | 281.2 | 38 (3.85%) |
| Portuguese 5 min | coreml | 0.956 | 0.880–0.982 | 0/6 | 314.0× | 0.286 | 0.454 | 0.035 | 0.213 | 956.8 | 1495.0 | 38 (3.85%) |
| Lecture | q4 | 3.518 | 3.431–3.586 | — | 508.2× | 0.106 | 2.856 | 0.284 | 0.986 | 631.8 | 351.1 | — |
| Lecture | coreml | 3.052 | 2.865–3.100 | 6/6 | 585.8× | 0.287 | 2.184 | 0.293 | 0.976 | 1062.7 | 1575.3 | — |

Peak is the highest sampled sum of physical process footprints at one instant per launch. RSS sums resident sizes and can count shared pages repeatedly. CPU time includes user and system time. Short peaks may be missed. These measures do not give the minimum required RAM or account for every GPU allocation. The compiled graphs occupy another 1,141 MiB on disk alongside the 392 MiB Q4 file and require space for temporary expanded weights during conversion.

The reviewed 988-word Portuguese excerpt produced identical text and segment hashes under both modes. On the lecture all six Core ML runs produced the same changed text and timing. Listening near 669 s confirmed that the changed noun lost a syllable. The full lecture lacks a reviewed transcript. On TED, the score against the 3,106 edited caption words improved by one edit. Both text and segment hashes changed. No corrections were applied to the transcripts or references.

## Reproduce on Apple silicon

Run from the Blood directory on an M1 or M5 Max with Xcode, macOS 15 or later, uv, FFmpeg, Blood 0.0.26, and the [verified WAVs and Q4 v2 directory](../ultra-m1/README.md#method) for that device. Keep generated weights and recordings local. Allow several GiB of temporary disk space. Conversion uses Python 3.11 and inference uses the pinned Python 3.12 worker.

```sh
set -eu
./build.sh
work=$(mktemp -d)
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
unset FSCRIPT_PYTHON_BINARY FSCRIPT_ULTRA_WIDE FSCRIPT_ULTRA_PARALLEL_LOAD
uv run --no-project --python 3.12 --with mlx==0.33.0 --with numpy==2.5.5 --with tokenizers==0.23.3 --with huggingface-hub==2.8.0 python ultra-coreml/pack.py "$Q4" "$work/expanded"
uv run --no-project --python 3.11 --with coremltools==9.0 --with numpy==2.4.6 python ultra-coreml/convert.py "$work/expanded" "$work/compiled"
export UV_OFFLINE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
uv run --no-project --python 3.12 python ultra-coreml/bench.py "$Q4" "$work/compiled" "$TED" "$PT" "$LECTURE" > "$work/trials.jsonl"
wc -l "$work/trials.jsonl"
```

The runner verifies WAV and source weight digests, checks stock text and segment hashes against the device controls, and records candidate differences without replacing any references. Treat changed words or times as a review requirement even if WER improves. The first run on a new host can include additional system compilation. Record that separately from subsequent runs.
