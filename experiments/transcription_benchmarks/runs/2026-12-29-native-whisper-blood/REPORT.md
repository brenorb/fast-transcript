# Native Whisper.blood — M5 Max, cold and warm (2026-12-29)

Upstream https://github.com/Heman10x-NGU/whisper.blood commit 504c2b633eeab9fbd8d55aac74b3d63343b93179 (MIT), compiled without source changes with official Blood 0.0.22 (archive SHA256 c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4). Original Metal selfcheck passed. FP16 English-only base.en and small.en; no PT-BR claim. Separate researcher-only warm harness changes CLI to run twice retaining GPU and loaded model; rebuild per-file buffers/encoder/decoder and read WAV each pass. Source diff retained. The original binary was used independently for each actual cold process total (Python monotonic, including exit); warm call through modified harness (complete second pass excluding result serialization), separate warm result latency measured immediately after first JSON line. All 24 original and resident pairs have identical segment-token hashes across their own cold/first/warm inference. Model weights not redistributed; HF ggerganov/whisper.cpp revision 5359861c739e955e79d9a303bcbc70fb988958b1; base.en SHA256 a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002; small.en SHA256 c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d.

Sources: existing canonical TED English benchmark; full audio 1139.110s; prefix 118.1255s cut at a caption gap, provenance in input-provenance.json. 302 normalized reference words on prefix and 3106 on full, publisher-caption agreement not human verbatim ground truth. Normalization lowercase and remove Unicode punctuation, as canonical evaluation. Identical audio for each arm. Three fresh processes per arm (output result cached in OS filesystem; no weights redownloaded), serial order rotated. No thermal stability assumption: full runs vary notably; report ranges and medians, not best-case claims. The full TED audio is not the original author's 3 LibriSpeech files.

| Audio | Model | Lanes | Original cold wall s (median) | Cold range s | Resident warm result s (median) | WER | RSS MiB |
|---|---|---:|---:|---:|---:|---:|---:|
| full | whisper.blood-base.en | 1 | 8.667 | 7.310–9.664 | 8.673 | 10.21% | 318 |
| full | whisper.blood-base.en | 8 | 3.184 | 1.672–4.778 | 3.523 | 10.24% | 318 |
| full | whisper.blood-small.en | 1 | 24.221 | 14.807–27.721 | 25.130 | 14.97% | 966 |
| full | whisper.blood-small.en | 8 | 13.943 | 5.660–15.922 | 14.547 | 8.08% | 966 |
| prefix | whisper.blood-base.en | 1 | 0.663 | 0.662–0.763 | 0.596 | 8.94% | 316 |
| prefix | whisper.blood-base.en | 8 | 0.376 | 0.373–0.384 | 0.300 | 10.60% | 316 |
| prefix | whisper.blood-small.en | 1 | 1.344 | 1.343–1.381 | 1.216 | 5.63% | 965 |
| prefix | whisper.blood-small.en | 8 | 0.802 | 0.801–0.811 | 0.696 | 5.30% | 965 |

Reproduction: use local scratch checkout from pinned upstream, build original with Blood 0.0.22, apply warm-harness.patch with `git apply --unidiff-zero` to a separate copy and build second binary. Put exact verified GGML weights in scratch models/, prepare the 118.1255-second prefix from canonical WAV using input-provenance.json, and place its local caption reference manifest en-prefix.json (same format as canonical manifest) in scratch. Copy native_benchmark.py there and run in isolated MLX Whisper tokenizer environment (0.4.3) with offline model settings. The script times original/second-pass and records aggregate metrics; do not add transient decoded tokens or recording files. Comparators will be reported separately in the same run directory once complete.
