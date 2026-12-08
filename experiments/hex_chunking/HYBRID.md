# Hybrid boundary-hint comparison

This study compares three fresh arms: the current canonical policy, the frozen
Hex-style policy from the first study, and a bounded hybrid. Production source
and defaults remain unchanged. Raw evidence from the earlier study stays intact.

## Hybrid definition, fixed before timing

- Keep canonical's first draft, two-second refresh cadence (one-second retry
  while empty), eight-second maximum revisable audio window and half-second
  recognition context. Keep acoustic speaker partitions and confirmation rules.
- Run Hex's pause/breath-valley detector on actual arriving normalized PCM.
  Mechanically change its fourteen-second ceiling to eight seconds; preserve
  the six-second pause target and the original detector/valley math. The pinned
  upstream remains unmodified; generated source records this one-constant change.
- Treat emitted soft boundaries as hints. Ignore hard-cut endpoints and Stop
  tails. Only use a hint at least three seconds beyond the current core start,
  inside its existing eight-second limit, after the detector emitted it.
- Split a draft at a usable hint while continuing to recognize its remaining
  available tail. Waiting for speaker confirmation cannot freeze the draft at
  the hinted endpoint. Commit only under the existing confirmation/silence rules.
- Keep one recognition schedule, the shared input cache, stable records and
  revisions, common projection, incremental edits, cancellation and durable PCM.
  Late/obsolete hints cannot rewrite a committed prefix or extend waiting.

## Measurement and acceptance

Use the same six complete public-audio scenarios as the first comparison, with
the same ASR and private speaker worker. Run all three arms afresh rather than
mixing historical timings with the hybrid. Rotate their order by case so each
arm appears first, second and third twice. No capture device opens.

Report quality, speaker-word errors/coverage, cold launch/first text and model
readiness, warm request latency and latest-cue age, changed-text gaps, Stop time,
all ASR requests/input/time, and wire traffic. Measure speaker work separately
after paced ASR. One observation per arm/case is a controlled comparison, not a
statistical speedup or general natural-meeting accuracy claim.

Apply the existing adoption checks independently to Hex and hybrid against the
fresh canonical control: no aggregate quality regression, at most one extra
short-case error, no long-case error increase, coverage within one percentage
point, latency within 0.5 seconds, and at least 30% fewer ASR calls and processed
input on alternating and long cases. Do not relax failed gates after observing
results. Also show hybrid versus Hex directly, regardless of adoption outcome.

Independently replay both detectors against each arm's retained normalized PCM.
Hint/cut positions must match and delivery timestamps may differ by at most the
100 ms source batch width. Source WAV/model hashes must match across all arms.
The frozen Hex payload is verified against its original source commit; edits to
new experimental adapters must not silently redefine that historical policy.

Validation compares no-hint hybrid requests/records against the exact baseline
schedule copied from the archived commit (its implementation is unmodified),
not against another entrypoint into the hybrid. Additional properties cover
early drafts, confirmation-cache reuse, future/obsolete hints, committed-word
immutability, bounded draft/cache, repeated polling and short Stop tails.

## Reproduce

The control and original Hex payloads are verified against the immutable first
study's manifest at `7add54d`. Rebuild those from that commit if needed. Build the
new hybrid from the same canonical base with the new patch:

```sh
python3 experiments/hex_chunking/build_candidate.py \
  --patch experiments/hex_chunking/hybrid.patch \
  --source-dir /tmp/hybrid-clean --target-dir /tmp/hybrid-target \
  --output-dir target/hex-chunking/hybrid \
  --speakers-binary /path/to/FastTranscriptSpeakers

python3 experiments/hex_chunking/hybrid_benchmark.py \
  --control /path/to/frozen-canonical/fscript \
  --hex /path/to/frozen-hex-style/fscript \
  --hybrid target/hex-chunking/hybrid/fscript \
  --speaker-model-dir /path/to/cached/speaker-models \
  --output-dir target/hex-chunking/three-way
```

All three payloads need the identical adjacent speaker helper. Model downloads,
fixture/oracle preparation and builds happen before pacing; cold runtime setup
is included, and warm requests keep their engine loaded. Raw events, request
traces, reference hashes, live cut/hint traces and per-arm metrics are retained.
The driver checkpoints after each arm and `--resume` checks all fingerprints.
