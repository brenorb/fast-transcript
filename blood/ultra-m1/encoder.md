# What limits Ultra on the M1?

On TED, the M1 spent **12.16 s encoding with Ultra FP16**. Whisper.blood base.en finished the entire command in 8.48 s. Ultra saved 3.52 s in decoding, too little to offset the encoder cost. On the M5 Max, Ultra's median encoder time fell to 1.94 s and it had the faster median overall.

These experiments used the [M1 setup and recordings](README.md) on 2026-12-30 at [1a7dfef](https://github.com/brenorb/fast-transcript/commit/1a7dfef8fb96a6a536a4e82e8cb0cea795602425). The probes ran in separate copies. The measurements below do not exercise the subsequent Q4 wide encoder or parallel startup options.

## Which stage explains the reversal?

| Chip | Model | Wall s | Encoder s | Decoder s | Wall minus decoder s |
| --- | --- | ---: | ---: | ---: | ---: |
| M1 | Ultra FP16 | 13.46 | 12.16 | 0.661 | 12.80 |
| M1 | Ultra Q4 v2 | 14.85 | 13.75 | 0.662 | 14.19 |
| M1 | Whisper.blood base.en | 8.48 | 3.77¹ | 4.183 | 4.30 |
| M5 Max | Ultra FP16 | 2.82 | 1.94 | 0.185 | 2.55 |
| M5 Max | Ultra Q4 v2 | 3.37 | 2.50 | 0.201 | 3.17 |
| M5 Max | Whisper.blood base.en | 3.20 | — | 1.742 | 1.38 |

Independent medians from six [M1](trials.jsonl) and six [M5 Max](../ultra-v2.jsonl) launches per configuration. The last column subtracts decoder time per launch. It includes startup, loading, audio handling, encoding and output. The Ultra FP16 encoder scaled by 6.28× across chips, compared with 2.40× for the Whisper decoder. The wall ranges for the two models overlap on the M5 Max. Hardware, OS and load all varied.

¹ [Three extra M1 helper runs](whisper.jsonl) exposed `tr.times.encode_ns / 1e9` in the reply of a copy of [the Whisper entry point](../metal_main.blood.in). The helper ran directly on the TED WAV, base.en weights and eight lanes. All three text hashes matched the CLI. Whisper counts cross-attention cache preparation inside encoding and computes mel features separately. Ultra counts mel features inside encoding. The M5 Max data has no separate Whisper encoder measurement.

## Inside Ultra

The Ultra encoder has 24 blocks of width 1,024, each with two feed-forward networks expanding to 4,096 channels. The base.en header reports six encoder layers of width 512. The models also segment audio differently.

[Three paired profiles per precision](stages.jsonl) used the first eight verified TED pieces (220.86 s) with resident weights. Synchronizing at stage boundaries raised median FP16 time from 2.25 to 2.56 s and Q4 from 2.57 to 2.92 s. Percentages below are medians of each group's share of **instrumented** time. They include synchronization costs and omit final output assembly.

| Encoder stage | FP16 | Q4 v2 |
| --- | ---: | ---: |
| Both feed-forward networks | 54.6% | 54.2% |
| Attention and projections | 25.8% | 28.7% |
| Convolution within blocks | 13.9% | 13.6% |
| Mel and subsampling | 4.0% | 3.3% |
| Relative position projection | 1.7% | <0.1% |

Q4 reduced peak physical footprint on TED by 79% and made 19 fewer word errors than FP16 on this M1. It took 10% longer. The decoder times differed by about 1 ms. A [projection microbenchmark](projections.jsonl) used real first-block inputs and the same Q4 weights either packed or expanded into dense FP16. Each cell is a median of nine measurements after warmup, with rotating order.

| Projection | 1,504 rows packed / dense (ms) | One row packed / dense (ms) |
| --- | ---: | ---: |
| Feed-forward input | 6.625 / 5.895 | 0.247 / 0.352 |
| Feed-forward output | 6.791 / 6.115 | 0.235 / 0.353 |
| Query, key and value | 5.194 / 4.642 | 0.255 / 0.364 |

Packed multiplication was faster for one row but took 11–12% longer for 4 × 376 rows. The larger inputs produced identical outputs in this probe. The one-row results differed slightly. This comparison isolates the multiplication paths for the same quantized values. It does not identify the cost of unpacking alone.

## Full TED experiments

[Resident screening](tune.jsonl) used the same eight pieces, one warmup (trial zero) and three timed trials per setting. Eight FP16 rows together took 2.110 s versus 2.255 s split. Compiling the block took 2.134 s after warmup but 3.40 s on first use. The following [series A](ab.jsonl) and [series B](unpack.jsonl) measured fresh CLI processes on the full talk with the original footprint sampler. Each row has three trials. Compare against the control in the same series and precision. All 21 launches matched the corresponding M1 text and segment hashes.

| Series | Variant | Wall s (range) | Speed | Peak MiB | Faster than paired control |
| --- | --- | ---: | ---: | ---: | ---: |
| A | FP16 control | 13.75 (13.19–15.51) | 82.8× | 2062 | — |
| A | FP16 batch of eight | 12.76 (12.68–16.11) | 89.3× | 2144 | 2/3 |
| A | Q4 control | 14.83 (14.55–15.04) | 76.8× | 429 | — |
| A | Q4 cache 128 MiB | 14.43 (14.38–14.52) | 78.9× | 513 | 3/3 |
| A | Q4 cache 512 MiB | 13.83 (13.67–15.35) | 82.4× | 891 | 2/3 |
| B | Q4 control | 17.13 (15.55–17.97) | 66.5× | 440 | — |
| B | Q4 unpack on demand | 17.28 (16.09–17.52) | 65.9× | 449 | 2/3 |

The FP16 experiment passed all eight rows to `encode_features` together instead of splitting them 4 + 4. The Q4 cache trials changed only the MLX idle cache limit from 32 MiB. Series B kept 32 MiB and used `mx.dequantize` with 4 bits and group size 64 before each dense multiplication. The worker hash identifies each copy. Decoder width stayed at eight throughout.

The FP16 change reduced median wall time by 7.2% but lost the third round. Increasing the Q4 cache to 128 MiB saved 2.7% and won all three rounds. At 512 MiB the median improved by 6.8% while peak footprint more than doubled. The change in control times between series shows why these small samples need replication. Matching base.en on this M1 would require roughly a 41% reduction in FP16 encoder time at fixed overhead. The feed-forward projections are the first place to investigate.
