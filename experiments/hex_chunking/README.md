# Hex chunking experiment

This benchmarks a boundary policy inside Fast Transcript's canonical pipeline;
it is not an application-versus-application or speech-model comparison. No
microphone/system capture devices open. The default app is unchanged.

The unmodified chunker and pause detector are pinned to Hex v3.6.1 in
`upstream.json`, with its MIT license. `oracle.rs` and `shim/` run that code
without Hex's application dependencies. Microphone gain is disabled, no call-app
speaker-floor hints are supplied, and VAD is held fixed with the control.
Those choices leave pause/hard-cut boundary decisions intact.

The isolated candidate feeds actual arriving, normalized PCM to the unmodified
chunker. Every cut records both its audio endpoint and the audio cursor at which
the decision became available. The oracle independently replays the retained PCM
in 20 ms blocks after each run and checks the live decisions, allowing only the
100 ms delivery granularity. Stop-only tails remain Stop-only. The experiment
preserves our acoustic speaker partitions, model, raw audio and timeline
projection; it does not replace them with Hex's You/Them presentation.

## Predeclared comparison

Use the existing complete public Portuguese/JFK utterances and alternating,
echo, overlap, pauses and 336-second long cases. Run a fresh current control
alongside the candidate on the same device with the same cached ASR/speaker
models, sequentially without competing model/build activity. Record every ASR
request, cold launch to first text, reported model load, warm request latency,
latest-cue age and changed-text gap separately, Stop latency, word/speaker-word
errors, labeled coverage, and wire traffic. Held-out third-voice quality is
separate. Setup/compilation/downloads are outside inference timers.

Automatic adoption requires no aggregate word/speaker-word regression, at most
one extra word error per short case, labeled coverage within one percentage
point, first text/latest-cue age/Stop within 0.5 seconds of control, and at least
30% fewer ASR calls and processed samples on alternating and long cases. Report
failures and individual tradeoffs; do not present one observation as a statistical
speedup. A failed gate can justify a narrower follow-up, not moving its threshold.

No new public command or everyday flag is introduced by this experiment.

## Isolated candidate and reproduction

`candidate.patch` applies only to the exact stable source commit
`fe1d0f4a5469b59ec0d0d6f9ec17314e2fa9ca21`. The builder archives committed
sources, so unrelated local SDK edits cannot enter the comparison. It uses a
zero-context patch with an explicit base revision. Ordinary/default scheduling
remains unchanged when no experiment plan is present in that isolated binary.

The candidate consumes completed Hex cuts rather than repeatedly recognizing a
growing prefix. It retains our acoustic speaker partitions and confirmation
gate, uses the cut's leading overlap inside each partition, and preserves the
same timeline, projection, edits, capture and recovery. Late identity updates
remain metadata-only. Any final remainder Hex's 300 ms tail rule would omit is
retained and reported explicitly; actual source samples are never fabricated.
No call-app UI speaker-floor hints or different VAD/gain policy are introduced.
An isolated dependency compiles Hex's Rust 2024 source while the application
keeps its existing Rust 2021 edition. No product dependency/default is changed.

An initial control completed, but a new byte-equality audit rejected its PCM:
the existing capture clock aligner slightly shifts/resamples the input. That
exploratory run is excluded from paired results. The final trial records input
WAV and retained PCM hashes separately; normalization is identical code in both
arms and runs against each capture clock. Crucially, candidate cuts use the
actual normalized samples, not a plan from the original WAV.

```sh
python3 experiments/hex_chunking/build_candidate.py \
  --source-dir /tmp/hex-candidate-clean \
  --target-dir /tmp/hex-candidate-target \
  --output-dir target/hex-chunking/candidate \
  --speakers-binary /path/to/FastTranscriptSpeakers

python3 experiments/hex_chunking/benchmark.py \
  --control /path/to/stable/fscript \
  --candidate target/hex-chunking/candidate/fscript \
  --speaker-model-dir /path/to/cached/speaker-models \
  --output-dir target/hex-chunking/paired
```

Both payload directories must contain the identical adjacent private speaker
worker. Models/dependencies must already be cached. Timing begins after oracle
and fixture preparation. Arms alternate order between cases. Results are saved
after every arm; `--resume` requires identical configuration and fingerprints.
Raw events, request traces, plans, reference hashes, PCM audit and transcripts
remain in the output directory. Separate speaker work runs after all paced ASR.
Pinned-source/model-cache preflight runs before a trial directory is created, so an unavailable
cache cannot leave an apparently started timing run behind.

Harness validation: all nine upstream pause tests and 19 benchmark tests pass,
including batching/prefix-causality properties and adoption-gate checks. The
isolated candidate passes 24 meeting schedule/attribution checks, including
decision-availability, confirmation-cache reuse, Stop-only tails and arrival
fragmentation. The complete candidate also passes 269 Rust unit tests (one manual
microphone check ignored), 17 command contracts and 9 CLI I/O checks.

## Completed comparison

[All measurements and decision](../../docs/benchmarks/hex-chunking-comparison-v1.md)
record six paired paced cases, including the 336-second case and held-out third
voice, plus twelve separate speaker-work probes. Every live candidate cut passed
the independent normalized-PCM replay audit. Raw evidence remains in
`target/hex-chunking/paired-v3`; no device opened.

The candidate reduced ASR calls 46.1%, processed input 23.2%, and request time
37.9% in these observations. Non-overlap errors fell from 55 to 34, while overlap
speaker-word errors rose from 44 to 46. First text moved from 5.3–5.7 seconds to
15.0–15.6 seconds. The candidate failed 25 of 61 predeclared adoption checks.
Production scheduling remains unchanged. The subsequent
[bounded-hint protocol](HYBRID.md) compares canonical, Hex-style and hybrid
afresh; the original paired observations above remain separate.

Regenerate the portable report from complete raw observations:

```sh
python3 experiments/hex_chunking/write_report.py \
  target/hex-chunking/paired-v3/report.json \
  --output docs/benchmarks/hex-chunking-comparison-v1
```
