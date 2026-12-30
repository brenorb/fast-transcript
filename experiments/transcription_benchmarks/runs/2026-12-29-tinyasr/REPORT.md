# TinyASR local M5 Max benchmark (2026-12-29)
Source: https://github.com/dkaraush/tinyasr commit c2e03f26442ab2e4b9e14c3919a85eede2f86d84; models https://huggingface.co/TelegramMessenger/TinyASR commit 0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239. Both Apache-2.0. CPU, 4 threads, beam 4, C API v10. No install in fscript or published changes. Three repetitions per arm; timed process wall clock, including model load. References same as prior local benchmark.
| Input | Pack | Cuts | Median wall | RTFx | WER | RSS MiB |
|---|---|---|---:|---:|---:|---:|
| PT 300.032 s | common | full | 1.72 | 174.44 | 8.30% |235.67|
| PT | common | quiet parts | 2.04 |147.07|8.70%|187.64|
| EN 1139.11 s | common | full | 8.68 |131.23|9.95%|269.59|
| EN | common | quiet parts |7.93|143.65|10.72%|269.06|
| EN | EN-RU-UK | full |10.01|113.80|8.05%|259.70|
| EN | EN-RU-UK | quiet parts |9.82|116.00|9.08%|272.36|

All 18 valid runs: no invalid or non-monotone word timestamps or end violations >0.2s; deterministic repeated output hashes. Initial assertion progress==1 failed on trailing silence; source file.rs returns NULL when no speech remains, so validated finite progress range and full frame input plus EOF drain instead. Short PT15s: 0.16s, 111.4 MiB, 3/37 word edits. Separate LID PT 0.9623 and EN 0.61065 restricted to en/es/it/pt. Simulated streaming first partial after audio fed PT4.6s/EN0.7s, not microphone. Explicit single-language session; mixed language not automatic. Pure silence no words.
Model SHA256: en-es-it-pt.tzf.gz 7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20; en-ru-uk.tzf.gz 5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53; silero 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13; tinylid gz 40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876.

## Reproduce
Checkout the pinned TinyASR source; build the static C API with `cargo build --release --locked --features c-api`. Copy the three research runner files into a scratch directory, compile `worker.c` and `live_lid.c` with clang and the pinned checkout's `include/tinyasr.h` and `target/release/libtinyasr.a` (system libraries as required by the target platform). Download the exact pinned model files, verify the compressed SHA256 values above, and decompress into scratch `weights/`. Use the sibling pause-batch-Parakeet `prepare.py` to create the same PT and EN canonical PCM parts/list files in a separate directory. Invoke `python3 benchmark.py <absolute-parts-dir> <absolute-unified-v2-dataset-dir> > metrics.jsonl` from scratch; its output JSONL contains only aggregate measurements and hashes. The temporary decoded text, audio, model weights and binaries are intentionally excluded from the published results.
