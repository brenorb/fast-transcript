# ✍️ fast-transcript

**`fast-transcript` transcribes large audio and video recordings locally, with a native macOS interface and a noninteractive CLI.**

Native macOS builds require macOS 14.2 or later.

On the development machine, this project handled **30 minutes in 2!*** while staying around **2.51 GB RSS** on the long run. In the same local test set, it beat **`mlx-whisper`**, **`insanely-fast-whisper`**, and **`parakeet-mlx`**.

<sub>* Benchmark run on a MacBook Pro M1. The exact long-run measurement was **29m47s** of Portuguese lecture audio transcribed in about **2m14s** (**13.38x real-time**).</sub>

The CLI binary is called **`fscript`**:

```bash
fscript lecture.mp3
fscript "https://example.com/video"
fscript lecture.mp3 notes/
fscript lecture.mp3 --last 5:00
fscript lecture.mp3 --stream
fscript 'https://example.com/video' --stream --json
fscript lecture.mp3 --start 10:00 --end 15:00
fscript lecture.mp3 --text
fscript lecture.mp3 --text=plain
fscript lecture.mp3 --text=compact
fscript lecture.mp3 --raw
fscript lecture.mp3 --srt
fscript lecture.mp3 --vtt
fscript lecture.mp3 --json
fscript lecture.mp3 --diarize lseend-dihard3
fscript lecture.mp3 --no-diarization --json --raw
fscript lecture.mp3 -n 2
fscript lecture.mp3 --model parakeet-ultra
fscript --list-models
```

Create notes from a completed transcript with the same command:

```bash
fscript notes lecture.speakers.txt
fscript lecture.mp3 --stream --json | fscript notes -
fscript agents
fscript agents set claude
```

Notes use your installed Codex, Claude Code, omp, or a saved custom command.
The default requires no flags and saves `lecture.speakers.notes.md`. Sign in with
the agent's own CLI first. Its configured provider handles the language model;
Fast Transcript keeps transcription local. See [agent notes](docs/agent-notes.md)
and `fscript notes --help` for model overrides, stdout/JSON, and custom agents.

`fscript models --json` exposes the same model catalog for desktop clients
and agents. `fscript models set ultra` saves the same preference as
`fscript --set-default-model ultra`; `models get --json` distinguishes the saved
choice from an active `FSCRIPT_MODEL_URL` override.

Export a completed transcript without running the model again:
`fscript export lecture.transcript.json --format srt`. The default export is
timestamped text; `--stdout` prints it, and JSONL from `--stream --json` also works.

`--srt` and `--vtt` subtitle output are experimental.

That is the whole point of this project. One command. Large audio. No babysitting.

For agent instructions, run `fscript skill`. Like Say It's skill interface,
`fscript skill path` returns a local Markdown file path when a tool needs one.

## Desktop app

For the native macOS app, run `scripts/build_macos_app.sh` from a checkout and
open `target/desktop/Fast Transcript.app`. Open/drop a file or paste a link to see
text arrive; copy, export, select a partial interval, choose a model, and create
notes with an installed external agent. The app uses the same CLI operations.
See [desktop setup and controls](docs/desktop.md) and the
[sequential app roadmap](docs/app-roadmap.md) for delivered and upcoming features.
The 1.3.0 developer build uses an existing local signing identity when configured.
See [Mac disk images, checksums and updates](docs/macos-distribution.md#disk-images-and-updates).

Press **⌘K** to find a saved meeting, imported file or note. Select a paragraph
in a saved meeting and use **Play from selection** to hear the original audio.
**Review** saves corrections separately. **Ask meetings** previews evidence before
you send it to an agent. Use **Storage** for verified archives, **Settings** for
personal spellings and **File queue** to process a folder.

See the [desktop guide](docs/desktop.md#local-library-and-transcript-review),
[CLI commands](docs/control-cli.md#library-and-review),
[design decisions](docs/roadmap-decisions.md), [file and dictation results](docs/benchmarks/roadmap-performance.md)
and [live speech trials](docs/benchmarks/live-speech-trials.md).

Microphone dictation is available through `fscript record` on macOS. Ctrl-C
finishes the clip; agents can use `fscript record --duration 10`. A warm JSONL
controller supports repeated recordings without reloading the model. See
[recording and its validation coverage](docs/recording.md). Desktop hold-to-talk
and a shared global shortcut passed native paste and focus-change acceptance.
See [dictation controls and validation coverage](docs/dictation-validation.md).

Live meeting capture is available in the development CLI as `fscript meeting`:
separate microphone/system tracks, live channel-attributed text, durable recovery,
and the same export/notes commands. `--duration 60 --json` supports unattended
runs. Live preview is followed by longer-context final recognition;
`fscript meeting transcribe SESSION` processes retained audio after interruption or
recognition failure. Default-device/format changes have bounded recovery.
The desktop provides one-click Record/Stop, live channel rows, saved-audio retry,
and notes through those same commands; see [desktop meeting controls and validation](docs/desktop-meetings.md).
Simultaneous native microphone/system capture, live text, recovery and menu
controls passed acceptance. See [current contracts and hardware coverage limits](docs/live-meetings.md).

Call inspection is available as `fscript calls`; `--watch --json` exposes the shared
confirmed call detector without recording or opening permission prompts; see
[call detection](docs/call-detection.md). `fscript calendar connect` enables optional
meeting titles from calendars already configured on macOS. The desktop gear menu
uses the same actions. See [calendar context and permission coverage](docs/calendar.md).
`fscript meeting watch` provides opt-in automatic recording through the shared
detector and capture service. [Automatic CLI behavior and current acceptance limits](docs/automatic-meetings.md)
cover call episodes, manual-stop suppression and cancellation. The desktop
gear/menu toggle uses the same service and keeps the ✍️ indicator visible while armed.

`python3 scripts/package_macos_app.py` builds and verifies an app ZIP with its
matching CLI, checksum and manifest. See [macOS packaging and delivery status](docs/macos-distribution.md)
for developer archives, installation, and the Developer ID/notarization path.

## Why this exists

I wanted a tool for **transcribing long classes and lectures quickly on a laptop while still using the computer for normal work**.

The existing options I tested had clear problems for this use case:

- **`insanely-fast-whisper`** was far too slow on this Mac once it fell back to CPU
- **`mlx-whisper`** was solid, but slower than I wanted for long lecture workflows
- **`parakeet-mlx`** had excellent memory numbers, but drifted into English on longer Portuguese segments unless heavily tuned

`fast-transcript` packages the ONNX Parakeet path that held up best in practice.

## What it does

- downloads the default **Parakeet TDT 0.6B v3 int8** model automatically if it is missing
- stores the extracted model in a persistent per-user application data directory
- keeps the downloaded tarball in the user cache directory
- accepts local audio/video files in formats supported by `ffmpeg`
- transcribes just a selected interval with `--start` / `--end`, or `--last 5:00`; timestamps retain their position in the original media
- streams text while local/piped/remote media is decoded with `--stream`; `--stream --json` exposes the [shared incremental protocol](docs/incremental-transcription.md) for agents and GUI clients
- accepts remote `http(s)` video/audio URLs supported by `yt-dlp`
- prefers platform-provided manual subtitles for remote URLs when available and diarization is not active
- falls back to downloading remote audio and transcribing locally when only auto-captions exist or no captions exist
- auto-converts unsupported audio to **16 kHz mono PCM16 WAV**
- uses **120s chunks** with **2s overlap** by default
- runs local speaker diarization by default via `fluidaudiocli process --mode offline`
- writes `<input>.speakers.txt` next to the input unless you choose a different output path
- can alternatively write raw transcript text via `--text`, with timestamps on by default, `--text=plain` for one line per segment, and `--text=compact` for a single flattened line
  - text modes never run diarization; explicit diarization flags are ignored with a warning
- can alternatively write experimental subtitle files via `--srt` or `--vtt`
- can alternatively write speaker-aware text via `--speakers`, defaulting to `HH:MM:SS - SPEAKER_01: ...`
- cleans pathological repeated-word runs such as `we we we we` into `we... we` by default, with `--raw` as the opt-out
- stays quiet by default: concise progress in the terminal, speaker-aware text on disk by default
- shows a spinner and chunk progress bar on interactive terminals

## Install

### Requirements

- `ffmpeg`
- `ffprobe`
- `yt-dlp` for remote URLs, or `uvx yt-dlp`
- `fluidaudiocli` on `PATH`, in a standard installation location, or configured through
  `FSCRIPT_DIARIZATION_BINARY` if you want speaker-aware diarization
  - when it is missing, `fscript` warns and continues without diarization
  - use `-d`, `--diarize`, or `--diarize lseend-dihard3` to require diarization explicitly

### Install with Homebrew

```bash
brew tap brenorb/tap
brew install fast-transcript
```

On Apple Silicon macOS, the tap also installs `fluidaudio-cli`, so the default speaker-aware mode works out of the box.

If you prefer the fully-qualified formula name:

```bash
brew install brenorb/tap/fast-transcript
```

If you previously used the old tap name, migrate with:

```bash
brew uninstall brenorb/fast-transcript/fast-transcript
brew untap brenorb/fast-transcript
brew tap brenorb/tap
brew install fast-transcript
```

On Apple Silicon macOS, Homebrew now installs `fast-transcript` from a proper bottle.
On Linux x86_64, the formula still installs from the published release binary.

### PyPI / uv

The PyPI package name for this project is **`fscript`**.
It requires Python 3.9+ and the target UX is:

```bash
uvx fscript lecture.mp3
uv tool install fscript
```

The release workflow builds wheels for:

- macOS arm64
- Linux x86_64

PyPI publishing is currently enabled for:

- macOS arm64

See [`docs/pypi-publishing.md`](./docs/pypi-publishing.md) for the release workflow details.

### crates.io / cargo

The crates.io package name is **`fast-transcript`** and it installs the `fscript` binary:

```bash
cargo install fast-transcript
```

See [`docs/crates-io-publishing.md`](./docs/crates-io-publishing.md) for the release workflow and one-time trusted-publisher setup.

### Install a prebuilt binary directly

GitHub Releases publish tarballs for:

- macOS arm64
- Linux x86_64

Each release also includes matching `.sha256` files.
Download the archive for your platform from the [GitHub Releases page](https://github.com/brenorb/fast-transcript/releases), verify the checksum if you want, then put `fscript` on your `PATH`.

### Build from source or install unreleased code

```bash
cargo install --git https://github.com/brenorb/fast-transcript
```

Or from a local clone:

```bash
cargo install --path .
```

On macOS, the build now auto-detects the active Xcode or Command Line Tools Clang runtime directories so `cargo test` keeps linking even if your Rust toolchain points at a stale `libclang_rt.osx` path.

### Development

For local development, install the checked-in git hooks once per clone:

```bash
scripts/install-git-hooks.sh
```

The pre-commit hook blocks Rust commits that would fail `cargo fmt --check` in CI.

## Quick start

```bash
fscript lecture.mp3
fscript https://www.youtube.com/watch?v=QSdh8Gj0mEg
```

This will:

1. ensure the default model exists
2. normalize the audio if needed
3. transcribe with the default chunking strategy
4. diarize with the default `coreml` backend
5. write `lecture.speakers.txt`
6. print the final absolute transcript path to `stdout`

For remote URLs, when diarization is active, the default speaker-aware flow is:

1. inspect the URL with `yt-dlp`
2. download the remote audio
3. run the normal local transcription + diarization pipeline

When diarization is not active, `fscript` first tries platform-provided manual subtitles directly unless you force `--local`.
That includes `-D` / `--no-diarization`, every `--text` mode, and the default speaker-aware mode when `fluidaudiocli` is unavailable and `fscript` falls back to plain transcription.

## Usage

Run `fscript` for a short introduction, `fscript help` / `fscript --help` for full
option help, or `fscript help manual` / `fscript --manual` for the complete offline
[CLI manual](docs/cli.md). `fscript --man-page` exports the same manual as roff:

```bash
fscript --man-page > fscript.1
man ./fscript.1
```

The checked-in `docs/fscript.1` is generated with
`python3 scripts/generate_man_page.py`; CI checks that it matches the manual.
The [CLI conventions review](docs/cli-guidelines.md) records the applicable
guidelines, tested behavior, and intentional interface choices.


```bash
fscript <media-or-url> [output-path]
fscript <media-or-url> -o output-path
fscript <media-or-url> --stdout
fscript <media-or-url> -
fscript <media-or-url> --speakers
fscript <media-or-url> --speakers=plain
fscript <media-or-url> --speakers=timestamps
fscript <media-or-url> --text
fscript <media-or-url> --text=plain
fscript <media-or-url> --text=compact
fscript <media-or-url> --raw
fscript <media-or-url> --json
fscript <media-or-url> --srt
fscript <media-or-url> --vtt
fscript <media-or-url> --diarize lseend-dihard3
fscript <media-or-url> --no-diarization --json --raw
fscript <media-or-url> -n 2
fscript --version
```

`<media-or-url>` can be a local audio file, a local video file, or a supported remote media URL.

Use `-` as the input to read piped media. Stdin input defaults to transcript contents on
stdout, so you can compose a pipeline directly:

```bash
cat lecture.wav | fscript - --text=plain
cat lecture.mp3 | fscript - --no-diarization --json | jq .text
cat lecture.mp3 | fscript - notes/ --text=plain
fscript lecture.mp3 --text=plain --output -
```

Piped media is spooled to a temporary file for seekable decoding and diarization,
then removed when the command finishes. Empty stdin and interactive terminal input
return an error with a pipeline example. An explicit file destination overrides the
stdout default; directory destinations use `stdin` as the filename stem.


When `fscript` writes the transcript to a file, it keeps progress and human-readable status on `stderr` and prints only the final absolute transcript path on `stdout`.
Use `-q` / `--quiet` to suppress progress, completion messages, and successful
model-worker diagnostics. Transcript contents, result paths, model queries, warnings,
and errors remain visible. SDK installers may still report dependency diagnostics
during first setup. Settings commands also accept `--quiet`; saving or resetting a
preference reports its confirmation on stderr.

That makes it easy to compose in shell scripts:

```bash
out=$(fscript lecture.mp3)
open "$out"
```

If the explicit `output-path` already exists as a directory, `fscript` writes the default filename for the chosen mode inside that directory.
If the path does not exist yet but ends with a trailing slash, `fscript` still treats it as a directory destination and writes the default filename inside it.

Optional overrides:

```bash
fscript lecture.wav custom-output.txt
fscript lecture.wav exports/
fscript lecture.wav -o custom-output.txt
fscript lecture.wav --stdout
fscript lecture.wav --speakers
fscript lecture.wav --speakers=plain
fscript lecture.wav --speakers=timestamps
fscript lecture.wav --text
fscript lecture.wav --text=plain
fscript lecture.wav --text=compact
fscript lecture.wav --raw
fscript lecture.wav --json
fscript lecture.wav --srt
fscript lecture.wav --vtt
fscript lecture.wav --diarize lseend-dihard3
fscript lecture.wav --no-diarization --json --raw
fscript lecture.wav -n 2
fscript lecture.wav --chunk 180 --overlap 3
fscript lecture.wav --chunk 0
fscript lecture.wav --model-dir ./models/parakeet/custom-copy
fscript lecture.wav --model-package ./models/parakeet-v3-int8.tar.gz
fscript lecture.wav --model-url https://example.com/parakeet-v3-int8.tar.gz
fscript lecture.wav --model https://example.com/another-parakeet-bundle.tar.gz
fscript https://www.youtube.com/watch?v=QSdh8Gj0mEg
fscript https://www.youtube.com/watch?v=QSdh8Gj0mEg --local
```

### Choose a model by name

Set a model once for future runs:

```bash
fscript --set-default-model ultra
fscript lecture.wav                       # uses Ultra
fscript lecture.wav --model onnx          # override for this run
fscript --get-default-model               # parakeet-ultra
fscript --reset-default-model             # restore the built-in default
```

The preference persists across shells and applies to scripts too. It is saved in
`default-model.json` in the platform's fast-transcript configuration directory
(`~/Library/Application Support/fast-transcript` on macOS). Model selection precedence
is explicit `--model` / `--model-url`, then `FSCRIPT_MODEL_URL`, then the saved preference,
then the built-in ONNX default. Setting a default accepts predefined model names and aliases;
it does not download or load a model. Settings commands run without an input file.


```bash
fscript --list-models
fscript lecture.wav --model parakeet-ultra
fscript lecture.wav --model redux
fscript lecture.wav --model phonon-2
fscript lecture.wav --model ultra --device cpu
fscript lecture.wav --model onnx
```

Model sources and revisions are predefined. The CLI downloads and caches the selected model;
you do not need to find a URL. The short aliases `onnx`, `redux`, `ultra`, and `phonon` work too.

| Model name | What our benchmarks support choosing it for |
| --- | --- |
| `parakeet-v3-int8` (default) | Native CPU with no Python runtime. Lowest 15-second Portuguese WER (0%) and quickest first result for that clip (0.83s). |
| `parakeet-redux` | Smallest model cache (171 MiB), with CPU and GPU support. |
| `parakeet-ultra` | Accuracy choice for our English and reviewed Portuguese lecture cases: MPS WER 9.72% on TED, 0.76% on LibriSpeech, and 4.05% on the lecture. |
| `phonon-2` | Fastest loaded GPU inference in the measured cases: 331.5x real-time on English TED via MLX. Higher Portuguese lecture WER (15.89%). |

These are the [canonical ASR v2 measurements](experiments/transcription_benchmarks/runs/2026-09-30-unified-v2/REPORT.md)
on an Apple M5 Max, using SDK workers and shared audio partitions; production CLI timings can differ.
The reviewed Portuguese lecture reference began as an Ultra draft, and a few recordings do not
establish a universal ranking. ONNX also had the lowest disagreement with the
[Portuguese TEDx automatic captions](experiments/transcription_benchmarks/runs/2026-09-30-pt-tedx-yvonne/REPORT.md)
(20.49%); those captions are not a human accuracy reference.

Redux, Ultra, and Phonon require [`uv`](https://docs.astral.sh/uv/getting-started/installation/).
On first use, `fscript` uses it to provision Python 3.12 and pinned model SDKs in isolated,
cached environments under the application data directory (`fast-transcript/runtimes`).
After setup succeeds, `fscript` runs that interpreter directly: it does not invoke `uv`,
resolve packages again, or touch the shared `~/.cache/uv` cache on subsequent runs.
Changing the pinned SDK versions provisions a separate environment. No API key is needed.
Model weights are also cached between runs.
Device selection defaults to `auto`: Photon uses an available CUDA/MPS GPU or CPU, and Phonon
uses MLX on supported Apple Silicon or CPU. `--device cpu` explicitly selects CPU;
`--device mps` works with Redux/Ultra and `--device mlx` works with Phonon.
The ONNX preset supports CPU only in this build. JSON output includes the selected model,
resolved device, source, and model revision or archive digest.

For custom ONNX models, `--model URL` and `--model-url URL` still accept a compatible Parakeet
TDT int8 bundle, with a separate cache for each URL. `--model-dir` selects an existing directory
for the chosen runtime; `--model-package` overrides a cached archive for ONNX only. When
transcribing a remote URL with text output, add `--local` to force the selected model instead
of using available manual captions.

Chunking:

- `--chunk 0`: disables chunking entirely
- when chunking is disabled, `--overlap` must stay at `0`
- otherwise `--overlap` must be smaller than `--chunk`

Raw text output modes:

- `--text`: transcript text with segment timestamps, one line per segment with `HH:MM:SS - ...`
- `--text=plain`: transcript text without timestamps or speaker labels, keeping one line per segment
- `--text=compact`: transcript text without timestamps or speaker labels, flattened to a single line
- text modes never run diarization; if you pass `-d`, `--diarize`, `--backend`, `--num-speakers`, or `--threshold`, `fscript` warns and continues without diarization
- when `--text` is active and you do not pass an explicit output path, the default file becomes `<input>.transcript.txt` for local inputs

Cleaning mode:

- cleaning is on by default and affects only the output being written for that invocation
- `--raw`: disables repeated-word cleanup for that invocation; it does not normalize segment timing
- it applies to JSON, speakers, text, SRT, and VTT outputs
- it is intentionally conservative and leaves ordinary repetition alone

Subtitle output modes:

- `--srt`: experimental SubRip subtitle file
- `--vtt`: experimental WebVTT subtitle file
- subtitle output is still experimental and may change
- if diarization is active, subtitle cues include normalized speaker labels such as `SPEAKER_01: ...`
- when `--srt` is active and you do not pass an explicit output path, the default file becomes `<input>.srt` for local inputs
- when `--vtt` is active and you do not pass an explicit output path, the default file becomes `<input>.vtt` for local inputs

Speaker-aware output modes:

- `--speakers`: speaker-aware output with timestamps, for example `00:12:34 - SPEAKER_01: ...`
- `--speakers=timestamps`: explicit alias for the default speaker-aware timestamped output
- `--speakers=plain`: speaker-aware output without timestamps, for example `SPEAKER_01: ...`
- if diarization is disabled or a segment has no speaker label, the line falls back to plain segment text without an `UNKNOWN:` prefix
- when no output mode is passed, `--speakers` is the default
- when `--speakers` is active and you do not pass an explicit output path, the default file becomes `<input>.speakers.txt` for local inputs

Remote default filenames:

- for remote URLs, default files are written in the current working directory
- if `yt-dlp` exposes a title or ID, `fscript` uses a sanitized version of that value as the file stem
- otherwise it falls back to a sanitized version of the URL itself

Environment overrides:

- `FSCRIPT_CONFIG_FILE`: override the default-model settings file location.

- `FSCRIPT_MODEL_DIR`
- `FSCRIPT_MODEL_PACKAGE`
- `FSCRIPT_MODEL_URL`
- `FSCRIPT_DIARIZATION_BINARY`
- `FSCRIPT_RUNTIME_DIR`: persistent directory for managed Python SDK environments and,
  unless `UV_CACHE_DIR` is explicitly set, their installer cache. Use a directory allowed
  by your execution environment; temporary directories lose the prepared runtime when cleaned.
- `FSCRIPT_PYTHON_BINARY`: optional interpreter override for Redux/Ultra/Phonon; it must have
  the pinned SDK versions (`moondream 2.4.1`, `kestrel 0.8.1`, `torch 2.14.0`,
  `tokenizers 0.23.3` for Photon, which calls `Tokenizer.token_to_id`;
  `fermion-research 0.2.3`, `torch 2.14.0` for Phonon). Normally `uv` handles this automatically.

### Restricted or offline environments

The first SDK installation and model download need network access and writable storage.
Prepare them by transcribing a short recording in an environment with those permissions
before running offline. Reuse the same `FSCRIPT_RUNTIME_DIR` and model cache afterward.
An already installed SDK can be selected with `FSCRIPT_PYTHON_BINARY=/path/to/venv/bin/python`;
`--model-dir /path/to/model` avoids downloading the selected SDK model's weights.
Moving the installer cache to `/tmp` alone does not provide the dependencies or model files
when network access is unavailable. `FSCRIPT_RUNTIME_DIR` does not override model cache paths
or grant sandbox permissions.

## Optional diarization

`fscript` automatically enables speaker diarization when `fluidaudiocli` is available.
`FSCRIPT_DIARIZATION_BINARY` takes precedence. Otherwise it searches `PATH`, next to the
running `fscript` executable, its adjacent `../libexec` directory, `~/.local/bin`,
`/opt/homebrew/bin`, and `/usr/local/bin`. Custom FluidAudio build directories must be
provided through `FSCRIPT_DIARIZATION_BINARY`; the CLI does not search arbitrary source checkouts.
If the helper is missing and you did not request diarization explicitly, `fscript` falls back to plain transcript segments after printing a warning on `stderr`.

To require speaker labels, specify the helper and backend explicitly.

```bash
FSCRIPT_DIARIZATION_BINARY=/path/to/fluidaudiocli fscript meeting.m4a --diarize coreml --stdout
```

Speaker labels identify separate voices, not people's names; match a label to a known
utterance before attributing it to a person.

By default, it:

1. runs the normal Parakeet ASR flow first
2. releases the ASR model
3. runs a separate `fluidaudiocli` diarization subprocess
4. merges diarization windows into ASR segments by temporal overlap

Modes:

Prefer the descriptive `--diarize` flag. The existing `-d` alias remains supported for compatibility; it does not mean debug.

- `--diarize`: enable diarization explicitly with the default `coreml` model
- `--diarize coreml`: `FluidInference/speaker-diarization-coreml` path via `fluidaudiocli process --mode offline`
- `--diarize lseend-dihard3`: alternate `FluidInference/ls-eend-coreml` DIHARD III path via `fluidaudiocli lseend --variant dihard3`
  - defaults to `--threshold 0.3`
- `-D` / `--no-diarization`: skip diarization entirely
- `--backend=coreml|lseend-dihard3|none`: legacy alias kept for backwards compatibility

Text-mode precedence:

- `--text`, `--text=plain`, and `--text=compact` always disable diarization
- if you combine a text mode with diarization flags, `fscript` warns and keeps the text mode semantics instead of running diarization

Controls:

- `-n N` / `--num-speakers N` is forwarded only to the default `coreml` backend
- `-t N` / `--threshold N` overrides the default diarization threshold for `lseend-dihard3`
- `lseend-dihard3` does not support `--num-speakers`; use the default threshold or override it with `-t` / `--threshold`

If you explicitly request `-d`, `--diarize`, or a concrete diarization model and `fluidaudiocli` is missing, `fscript` returns a clear backend error before audio processing, model setup, or transcription.

## Defaults

- model dir:
  - macOS: `~/Library/Application Support/fast-transcript/models/parakeet-tdt-0.6b-v3-int8`
  - Linux: `~/.local/share/fast-transcript/models/parakeet-tdt-0.6b-v3-int8`
- model package cache:
  - macOS: `~/Library/Caches/fast-transcript/parakeet-v3-int8.tar.gz`
  - Linux: `~/.cache/fast-transcript/parakeet-v3-int8.tar.gz`
- model URL: `https://huggingface.co/brenorb/parakeet-tdt-0.6b-v3-int8-onnx-bundle/resolve/main/parakeet-v3-int8.tar.gz?download=1`
- chunk seconds: `120`
- chunk overlap seconds: `2`
- default diarization mode: `coreml` when `fluidaudiocli` is available
- cleaning: on
- default local output path: `<input>.speakers.txt`
- local output path with `--json`: `<input>.transcript.json`
- local output path with `--text`: `<input>.transcript.txt`
- local output path with `--srt`: `<input>.srt`
- local output path with `--vtt`: `<input>.vtt`
- local output path with `--speakers`: `<input>.speakers.txt`
- remote default filenames: sanitized video title or URL stem in the current working directory

## Benchmarks

These are **local development benchmarks**, not universal claims. They were run on the same Apple Silicon Mac used during development, using a Portuguese lecture clip and the same broader workflow comparison.

### 2-minute lecture clip

| Engine | Setup | Speed | Peak RSS | Notes |
| --- | --- | ---: | ---: | --- |
| **fast-transcript** | Parakeet ONNX | **13.06x** real-time | **2.25 GB** | Best balance of speed and reliability |
| `mlx-whisper` | `whisper-large-v3-turbo` | `5.25x` | `1.70 GB` | Good quality, slower |
| `parakeet-mlx` | tuned for quality | `4.92x` | `1.29 GB` | Needed substantial tuning |
| `parakeet-mlx` | raw greedy | `10.16x` | `0.57 GB` | Faster on short audio, drifted into English on longer PT-BR |
| `insanely-fast-whisper` | `whisper-large-v3` CPU | `0.30x` | `6.18 GB` | Accurate, but too slow here |
| `insanely-fast-whisper` | MPS + fallback | `0.31x` | `3.04 GB` | Small gain, same general problem |

### Long lecture run

| Engine | Audio | Speed | Peak RSS | Notes |
| --- | --- | ---: | ---: | --- |
| **fast-transcript** | `29m47s` lecture | **13.38x** real-time | **2.51 GB** | Stable long run with default chunking |

### Practical reading

- `fast-transcript` was not the absolute fastest thing we saw in every synthetic case
- it **was** the best result once long Portuguese lecture audio, transcript quality, and unattended runs all mattered at the same time
- that is the target workload for this repo

## Output format

Default output is speaker-aware text and includes:

- segment timestamps
- speaker labels when diarization returns them
- cleaned repeated-word runs unless you pass `--raw`

JSON output via `--json` includes:

- merged transcript text
- model path
- original input path
- prepared WAV path
- whether a remote URL used manual subtitles or the local model
- whether `ffmpeg` normalization was used
- load time
- transcribe time
- chunk configuration
- per-chunk timing
- transcript `segments`
- optional `speaker_diarization` metadata

### Segment timing with overlapping chunks

`segments` contains audio-relative `start_s` / `end_s` intervals assembled in
chunk processing order. With a positive `--overlap`, independently decoded
boundary cues can overlap or start before the preceding cue ends. The array
is not guaranteed to be a globally sorted, non-overlapping timeline.

This applies to the advanced raw JSON path, for example:

```bash
fscript audio_2min.wav -D --json --raw --chunk 60 --overlap 3
```

A segment ending at 62 seconds can be followed by one starting at 59 seconds.
`--raw` only disables repeated-word cleanup; `--clean` changes text and does
not repair timestamps. Boundary text deduplication still runs during chunk
assembly, but different independently decoded text may retain both intervals.

Programmatic consumers should treat cues as time intervals. A consumer that
requires disjoint cues must choose its own overlap policy (for example, merging
adjacent overlapping cues while retaining their text). Sorting by `start_s`
alone does not remove overlapping durations. Avoid dropping an interval merely
because it starts before the previous interval ends: it may contain distinct
words.

`--overlap 0` removes audio overlap introduced by chunking. `--chunk 0` disables
chunking entirely; individual backend cues can still overlap. These options do
not establish a universal non-overlap guarantee for every model. Keep original
intervals if exact backend timing matters.

When diarization is enabled, each transcript segment may include:

- `speaker`

Alternative output modes:

- `--speakers`: speaker-aware text with timestamps
- `--speakers=timestamps`: explicit speaker-aware text with timestamps
- `--speakers=plain`: speaker-aware text without timestamps
- `--text`: transcript text with segment timestamps
- `--text=plain`: transcript text without timestamps, one line per segment
- `--text=compact`: transcript text without timestamps, flattened to one line
- `--json`: structured JSON benchmark/transcript payload
- `--srt`: experimental subtitle file
- `--vtt`: experimental subtitle file

## Diarized script renderer

If you want screenplay-style speaker blocks from `fscript --json`, use [`scripts/render_diarized_transcript_script.py`](./scripts/render_diarized_transcript_script.py).
It merges consecutive turns from the same speaker by default, normalizes labels like `S1` to `SPEAKER_01`, and leaves unlabeled segments as plain text unless you pass `--unknown-speaker-label`.
See [`docs/render-diarized-script.md`](./docs/render-diarized-script.md) for the exact defaults and examples.

## Motivation

This project is optimized for **large lectures and classes**, including files in the **30-minute to 2-hour** range, where:

- startup friction matters
- background CPU usage matters
- memory spikes matter
- brittle hand-tuned command lines become a tax

The design goal is not “highest benchmark on a cherry-picked GPU server”.
The goal is “transcribe big local lecture audio fast enough that you actually keep using it”.

## Inspiration

This project was heavily informed by:

- [Handy](https://github.com/cjpais/Handy)
- [GLaDOS](https://github.com/dnhkng/GLaDOS)
- [transcribe-rs](https://github.com/cjpais/transcribe-rs)

In particular, the ONNX Parakeet path here was shaped by the packaging and implementation ideas used in Handy and GLaDOS.

## Default model bundle

The default auto-download bundle is published in our own Hugging Face model repository:

- [brenorb/parakeet-tdt-0.6b-v3-int8-onnx-bundle](https://huggingface.co/brenorb/parakeet-tdt-0.6b-v3-int8-onnx-bundle)

This keeps the default install path tied to the exact validated tarball instead of an app-specific blob host.

## License

MIT
