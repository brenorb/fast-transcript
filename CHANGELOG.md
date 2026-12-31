# Changelog

## Unreleased

The next app version is 1.3.0. Developer archives identify their source commit;
this version has not been tagged or published as a stable desktop release.
Native automatic-call/calendar acceptance and signed distribution remain open in
the [delivery ledger](docs/app-roadmap.md).

- Search the desktop library, correct a separate copy, rename speakers, split transcripts and play original audio from a paragraph.
- Preview meeting evidence before asking an agent, check citations and select notes templates.
- Warm dictation during the hold, buffer worker audio for files and dictation and apply personal spelling rules.
- Show recording devices and saved positions, queue local files and verify audio archives before removal.
- Build verified disk images and check stable Mac releases on demand. See [design and evaluation](docs/roadmap-decisions.md).
- Split long recognition segments into readable SRT/VTT cues: at most two balanced lines of 42 characters and 7 seconds per cue, broken at word boundaries (preferring punctuation), with each piece timed in proportion to its characters.

### Earlier 1.2.0 development work

- Add hold-to-talk dictation, Control–Shift–Space, warm local inference, and native paste through the shared recording CLI.
- Record local meetings with separate microphone/system tracks, incremental text, durable audio recovery, shared CLI/desktop controls, and a monochrome ✍️ menu-bar icon.
- Add passive process-attributed call detection, optional local calendar titles, and explicit opt-in automatic recording with shared admission, deduplication, stop and cancellation rules.
- Package matching macOS app/CLI archives with checksum manifests, signature and extraction checks, hardened-runtime support, and an existing-credential Developer ID/notarization path. Manual branch builds provide developer artifacts; credentialed distribution is not yet accepted.

- Add fscript skill for bundled agent instructions and fscript skill path for a Say It-style local skill path, without model startup or login.

- Consolidate every action under fscript, removing fscriptctl from binaries, packages, and the desktop. Everyday file/URL transcription still needs no subcommand or extra flags; model/agent catalogs default to listing.

- Add the native macOS file/URL app with incremental text, partial selection, shared model/agent preferences, copy/export, external notes, cancellation, and supervised cleanup on Quit.
- Build a local ad-hoc-signed app containing matching CLI helpers; add native drag transport properties and app-bundle checks to macOS CI.

- Export generated Markdown notes through `fscript export --format markdown`, preserving the document and reusing atomic output without another agent invocation.

- Reject missing local media and directory inputs before model setup or decoding, with the same direct path errors in batch, streaming, and desktop use.

- Add the native macOS process/protocol client with pre-EOF pipe delivery, strict JSONL lifecycle checks, cancellation, and CLI/batch differential tests.

- Export completed JSON/JSONL transcripts with `fscript export`, reusing text, speaker, SRT, VTT, and JSON renderers without rerunning inference.

- Expose the shared model catalog, saved preference, and effective environment override through noninteractive `fscript models` commands and versioned JSON.

- Add `fscript notes TRANSCRIPT` for English summaries, key points, decisions, action items, and open questions using installed Codex, Claude Code, omp, or literal custom commands.
- Save agent preferences, accept complete text/JSON/JSONL input through files or stdin, preserve source timestamps, and share timeout/cancellation and atomic output behavior across providers.
- Bundle the single `fscript` executable with offline help/manuals and matching artifact checks.

- Stream local files, piped media, and remote audio through a shared bounded chunk pipeline with early text and versioned JSONL events.
- Reuse the loaded model for a streaming job, support final exports and optional final diarization, and clean up job processes on cancellation or closed stdout.

- Transcribe selected media intervals with `--start`, `--end`, or `--last`, keeping original source timestamps.
- Crop local audio before inference and request remote audio sections through yt-dlp; filter manual captions without loading a model.
- Document the sequential app roadmap, pinned reference-app study, and CLI architecture guided by clig.dev.

## 1.1.3 - 2026-06-24

- add a crates.io trusted-publishing path to the tagged GitHub release workflow
- add `cargo publish --dry-run --locked` to CI so packaging regressions fail before release
- document the one-time crates.io publisher setup and make `cargo install fast-transcript` a first-class install path
- clarify the install and packaging docs around PyPI wheels, release archives, remote output defaults, and the diarized transcript helper script

## 1.1.2 - 2026-06-16

- make the help text spell out the real default as `--speakers=timestamps` instead of the shorter `--speakers` alias

## 1.1.1 - 2026-06-16

- make `--text`, `--text=plain`, `--text=compact`, and `--text=timestamps` always suppress diarization
- ignore explicit diarization flags in text modes with a warning instead of running diarization anyway
- add parser and CLI smoke coverage so text outputs never invoke the diarization helper

## 1.1.0 - 2026-06-16

- change `--text=plain` to preserve one transcript line per segment instead of flattening everything into a single line
- add `--text=compact` for the previous single-line text output behavior
- update CLI help, README examples, and smoke coverage so the text output modes are explicit

## 1.0.3 - 2026-06-16

- fix the release workflow artifact naming so the PyPI publish job downloads the macOS wheel artifact produced by the build matrix
- keep the release archive naming aligned with Homebrew while restoring a successful PyPI publish path

## 1.0.2 - 2026-06-16

- document local video files as valid `fscript` inputs alongside audio files and remote media URLs
- switch help and README usage examples from `<audio-or-url>` to `<media-or-url>` so the CLI surface matches real behavior
- add release artifact checks so the built binary and the published PyPI wheel must expose the same version and help output
- restore architecture-specific GitHub release archive names so Homebrew and the release workflow target the same asset names

## 1.0.1 - 2026-06-09

- clarify `--speakers` help to document the explicit `timestamps` alias
- tighten the `fscript --help` layout around the default invocation and grouped option sections
- default to `coreml` diarization when `fluidaudiocli` is available, with descriptive warnings before falling back to plain transcription
- sanitize user-specific home directory paths in help output

## 1.0.0 - 2026-05-31

- redesign the CLI around a v1 default flow: `fscript <audio>` now writes a cleaned, timestamped, speaker-aware transcript next to the input
- add first-class output modes for `--speakers`, `--text`, `--json`, `--srt`, and `--vtt`
- make timestamps the default for human-readable text outputs, with `=plain` as the explicit opt-out
- enable local diarization by default with `coreml`, while supporting `--backend=lseend-dihard3` and `--backend=none`
- add `--raw`, `--local`, `--chunk`, `--overlap`, `-n/--num-speakers`, and `-t/--threshold`, with clearer validation for conflicting flags
- default `lseend-dihard3` runs to `--threshold 0.3`
- add optional transcript cleanup that applies consistently across JSON, speakers, text, SRT, and VTT outputs
- support remote inputs with local fallback when platform subtitles are missing or insufficient
- split the old monolithic binary into focused modules for CLI parsing, audio prep, model handling, output rendering, remote handling, progress reporting, and transcription orchestration
- validate the release line with Rust tests, clippy, benchmark reruns, and real transcript comparisons against published site artifacts
- rename the Homebrew tap path to `brenorb/tap`
- users migrating from the old tap should switch from `brenorb/fast-transcript` to `brenorb/tap`

## 0.2.9 - 2026-05-26

- print the final absolute transcript path to `stdout` when writing to a file
- keep progress and completion status on `stderr` so `fscript` stays shell-friendly
- cover the new file-output contract with Rust tests
