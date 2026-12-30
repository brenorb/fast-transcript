# Myaku and Ultra Q4 v2

Keep the original scheduler. On the 29:47.588 lecture, the original native Blood CLI finished in 4.616 s at 633.9 MiB peak. Native threaded prefetch took 4.722 s at 632.3 MiB. In the separate Linux comparison, switching the same binary from threads to fibers took 4.873 s to 5.160 s, with 64.0 MiB peak guest RSS in both cases. The overlapping ranges and varying encoder times make these small samples unsuitable for assigning a precise cost to the scheduler.

| Recording | Threads s | Fibers s | Change in median wall | Faster fiber trials | Fibers per run | Native cut search ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PT 5 min | 1.194 | 1.146 | −4.0% | 2/4 | 1 | 0.224 |
| TED | 3.236 | 3.519 | +8.8% | 0/4 | 5 | 2.552 |
| Cozinha de Pedra | 4.873 | 5.160 | +5.9% | 2/4 | 8 | 4.318 |

**Why the opportunity is small.** [Native cut timings](cuts.jsonl) cover the entire recording after the first batch, using the original lane search on resident 16 kHz PCM. The [probe](cuts.py) takes 100 measurements after a warmup. On the lecture the work eligible for prefetch took about 0.09% of the original native CLI time. The encoder alone took a median 3.653 s. Myaku's [server tests](https://github.com/NathanFlurry/myaku/blob/2e8fa07052d272ab35c534f3f31ec302281c2ceb/BENCHMARKS.md) involve many concurrent waits. This CLI has at most one cut task alongside one inference request.

**Integrity.** All [72 runs](results.jsonl) matched the [previous Q4 v2 results](../ultra-v2.jsonl) by input SHA-256, duration, decoder step count, verbatim output hash and timestamped segment hash. The runtime reported 56 fiber forks across 12 fiber launches. The previously scored WER therefore carries over unchanged at 3.85% on PT 5 min and 9.18% on TED. The lecture lacks a human reference. The prior [Whisper small.en result](../ultra-v2.md) on TED was 8.08%, 34 fewer edits across 3,106 reference words. Whisper was not rerun here.

## What ran

We built [Nathan Flurry's Myaku at 2e8fa07](https://github.com/NathanFlurry/myaku/tree/2e8fa07052d272ab35c534f3f31ec302281c2ceb) from source with Blood 0.0.19, then rebuilt fscript with that compiler and its own std in an empty workspace. [Myaku requires x86-64 Linux for fibers](https://github.com/NathanFlurry/myaku/blob/2e8fa07052d272ab35c534f3f31ec302281c2ceb/DETAILS.md). The original CLI uses subprocesses but never forks Blood tasks in this path. An environment variable alone would exercise zero fibers.

The original code already reads one batch ahead during inference. The [experimental change](../lanes.blood) moves the search for quiet boundaries of that next batch into a scoped task while the CLI awaits the current GPU response. Each task borrows the same bounded PCM buffer. Only one task can be in flight. The first batch has no predecessor. On a worker error, the task is cancelled before leaving the scope.

| Mode | CLI | Next cuts | Inference |
| --- | --- | --- | --- |
| mac-base | Blood 0.0.26 at 1a7dfef | original | local Metal |
| mac-serial | Blood 0.0.26 at e99c754 | prefetch off | local Metal |
| mac-task | same native binary | prefetch on, OS threads | local Metal |
| serial | Myaku, Linux x86-64 | prefetch off | Mac Metal via bridge |
| threads | same Linux binary | prefetch on, OS threads | Mac Metal via bridge |
| fibers | same Linux binary | prefetch on, two Myaku schedulers | Mac Metal via bridge |

**Compare fibers to threads to isolate the scheduler.** Compare mac-task to mac-serial for the native scheduling change and to mac-base for the previous branch. The Linux runs include Rosetta on OrbStack, Linux FFmpeg and a file-based protocol bridge to the same local MLX/Metal worker. They cannot predict native macOS Myaku performance. [Staging](stage.py) disables the unused ONNX bindings, types a test constant for 0.0.19 and emits runtime counters. The harness rejects thread fallback, trapped tasks, unfinished tasks and unexpected fork counts.

All jobs use Apple M5 Max, macOS 27.0.1, eight lanes, no diarization, Parakeet Ultra Q4 v2 (392 MiB on disk). Weights SHA-256 `b24732312c70ec11c51cc02488e1e8614cf4c7665182c6955a3b5e047d6145a1`. Linux CLI SHA-256 `555c77697cc40a8dfbf6d49585e4a4b98dbd67cd4ea3f6c4b739288c94a1749f`. No audio left this machine. The inputs are the five-minute Portuguese fixture, the joined Ken Robinson TED recording (18:59) and the recovered Cozinha de Pedra YouTube audio QSdh8Gj0mEg (29:47.588).

## Measurements

Each cell is an independent median over four fresh launches per input and mode, reversing the order in consecutive trials and rotating it after each pair. Wall time in seconds includes process startup, FFmpeg, model loading from cached files, inference, merging, JSON output and CLI exit. Guest time starts inside an already running container and ends when its CLI exits. It excludes Docker invocation and final host worker teardown. Native time includes the footprint wrapper. Both exclude setup, compilation, downloads and verification. Times vary with host activity. No warm session, energy, idle GPU use, streaming or dictation was measured here.

Mac MiB is the [sampled peak physical footprint](../bench_footprint.c) of the full CLI tree for native rows or of the Metal worker tree alone for Linux rows. Guest MiB is Linux RUSAGE_CHILDREN maximum RSS of the largest process, including emulation effects. CPU columns are user plus system seconds in the respective process scopes. The memory columns cannot be added or used to infer minimum RAM. Load, encoder and decoder columns are worker-reported seconds.

| Input | Mode | Wall s | Range s | Speed | Load s | Enc s | Dec s | Mac MiB | Mac CPU s | Guest MiB | Guest CPU s |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| pt5 | mac-base | 1.071 | 0.78–1.27 | 282.2× | 0.149 | 0.557 | 0.060 | 560.0 | 0.260 | — | — |
| pt5 | mac-serial | 1.024 | 0.83–1.36 | 292.9× | 0.135 | 0.527 | 0.058 | 555.1 | 0.264 | — | — |
| pt5 | mac-task | 1.005 | 0.96–2.27 | 298.8× | 0.128 | 0.539 | 0.062 | 539.9 | 0.248 | — | — |
| pt5 | serial | 1.214 | 1.09–1.33 | 247.2× | 0.141 | 0.473 | 0.046 | 506.1 | 0.744 | 63.9 | 0.725 |
| pt5 | threads | 1.194 | 1.06–1.30 | 251.4× | 0.130 | 0.492 | 0.045 | 504.9 | 0.762 | 63.9 | 0.688 |
| pt5 | fibers | 1.146 | 1.06–1.45 | 262.1× | 0.131 | 0.453 | 0.047 | 501.4 | 0.702 | 63.7 | 0.682 |
| ted | mac-base | 3.265 | 3.24–3.56 | 348.9× | 0.164 | 2.431 | 0.233 | 605.5 | 0.904 | — | — |
| ted | mac-serial | 3.664 | 2.92–3.83 | 311.6× | 0.156 | 2.800 | 0.264 | 586.5 | 0.814 | — | — |
| ted | mac-task | 3.292 | 3.18–3.45 | 346.0× | 0.136 | 2.524 | 0.237 | 618.9 | 0.841 | — | — |
| ted | serial | 3.442 | 3.22–3.86 | 331.4× | 0.131 | 2.538 | 0.236 | 591.5 | 1.986 | 63.8 | 1.175 |
| ted | threads | 3.236 | 3.07–3.40 | 352.4× | 0.129 | 2.258 | 0.233 | 582.9 | 1.843 | 63.8 | 1.169 |
| ted | fibers | 3.519 | 3.35–4.00 | 324.2× | 0.156 | 2.523 | 0.236 | 543.7 | 2.010 | 63.8 | 1.214 |
| aula | mac-base | 4.616 | 4.47–5.02 | 387.3× | 0.119 | 3.653 | 0.351 | 633.9 | 1.159 | — | — |
| aula | mac-serial | 4.654 | 4.34–5.14 | 384.5× | 0.133 | 3.703 | 0.330 | 676.7 | 1.262 | — | — |
| aula | mac-task | 4.722 | 4.63–4.78 | 378.6× | 0.158 | 3.747 | 0.328 | 632.3 | 1.320 | — | — |
| aula | serial | 4.986 | 4.66–5.19 | 358.5× | 0.120 | 3.877 | 0.346 | 601.3 | 2.871 | 63.9 | 1.400 |
| aula | threads | 4.873 | 4.49–5.51 | 368.2× | 0.152 | 3.706 | 0.328 | 585.3 | 2.935 | 64.0 | 1.875 |
| aula | fibers | 5.160 | 4.50–5.34 | 346.5× | 0.168 | 3.912 | 0.309 | 599.8 | 3.407 | 64.0 | 1.943 |

## Reproduce

Start in `blood/` on the experimental branch with stock Blood 0.0.26 on PATH. Build the [native CLI](../README.md) here and in a separate checkout at `1a7dfef`. Set `BASE` to the latter binary and `Q4` to the [packed v2 directory](../ultra-v2.md). Point `PT5`, `TED`, and `AULA` to the exact local WAV files. The harness recognizes them by SHA-256 in [ultra-v2.jsonl](../ultra-v2.jsonl). Install Docker with Linux amd64 support (OrbStack with Rosetta here), FFmpeg, Python 3.12+, uv and the cached worker packages from [sdk.blood](../sdk.blood). The compiler build used a 16 GB guest. Run in a fresh private directory. Only mount that directory.

```sh
set -eu
LAB=$(mktemp -d /private/tmp/fscript-myaku.XXXXXX)
VM="myaku-${LAB##*.}"
cp -R myaku "$LAB/tools"
python3 myaku/stage.py . "$LAB/linux"
cc -O2 bench_footprint.c -o "$LAB/footprint"
git clone https://github.com/NathanFlurry/myaku.git "$LAB/myaku"
git -C "$LAB/myaku" checkout --detach 2e8fa07052d272ab35c534f3f31ec302281c2ceb
curl -fLsS https://github.com/anomalyco/blood/releases/download/v0.0.19/blood-0.0.19-linux-x86_64.tar.gz -o "$LAB/seed.tgz"
echo "1ed9c1a22f26a5de04901a0cd2ac4e5dc86fc74dc1151231d30cc01f88a1b9c8  $LAB/seed.tgz" | shasum -a 256 -c -
docker run --rm -d --platform linux/amd64 --name "$VM" -v "$LAB:/lab" -w /lab ubuntu:24.04 sleep infinity
docker exec -i "$VM" bash -es <<'BUILD'
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -qy --no-install-recommends clang lld build-essential ca-certificates time python3 ffmpeg
mkdir /seed /fresh
tar xzf /lab/seed.tgz -C /seed
cp -R /lab/myaku /myaku
cd /myaku
export BLOOD_STD_STORE=0 BLOOD_CALLS=off
loader=/lib64/ld-linux-x86-64.so.2
"$loader" /seed/blood build blood.drive.main -o /out-blood
cd /fresh
mkdir home
export HOME=/fresh/home XDG_CACHE_HOME=/fresh/home/.cache
cp -R /myaku/std .
cp -R /lab/linux fscript
echo 'Workspace { members: ["std", "fscript"] }' > workspace.blood
"$loader" /out-blood check fscript.main
"$loader" /out-blood build --release fscript.main -o /cli
"$loader" /out-blood test fscript
BUILD
cp "$PT5" "$LAB/pt5.wav"
cp "$TED" "$LAB/ted.wav"
cp "$AULA" "$LAB/aula.wav"
export UV_OFFLINE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
python3 myaku/bench.py "$LAB" "$Q4" "$BASE" "$(command -v uv)" "$VM" --runs 4 > "$LAB/results.jsonl"
python3 myaku/cuts.py "$LAB/pt5.wav" "$LAB/ted.wav" "$LAB/aula.wav" > "$LAB/cuts.jsonl"
python3 myaku/verify.py "$LAB"
docker stop "$VM"
```

The explicit ELF loader avoids a Rosetta BSS error in the seed executable. The compiler uses the checked-out standard library in a fresh workspace. No global toolchain change is needed. Run `python3 myaku/verify.py` for the checked-in rows. The scratch directory contains local copies of audio and should stay private.
