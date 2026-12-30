# What the TED captions leave out

The [M5 Max comparison](ultra-v2.md#what-accounts-for-the-ted-difference) gives Whisper small.en 251 word edits (8.08%) and Ultra Q4 v2 285 (9.18%). Q4 has 68 more insertions, 21 fewer substitutions and 13 fewer deletions. Some of the insertions are audible speech. Dropping them automatically would lose part of the recording.

The [M1 comparison](ultra-m1/README.md) has different transcript hashes and a different gap, 253 versus 284 edits. **The listening results below apply only to the M5 Max.** Both original scores stand.

## What was audible

I reviewed all 50 [selected clips](ultra-ted-review.json) with the proposed words visible. This was a single, non-blind AI listening pass. There was no independent human adjudication. Each cell gives the number of clips and the number of normalized words in those clips. A partially clear phrase counts in full as uncertain.

| Finding | Q4 only, clips / words | small.en only, clips / words |
| --- | ---: | ---: |
| Audible restart or repetition | 12 / 21 | 0 / 0 |
| Other audible speech | 9 / 15 | 1 / 3 |
| Audible hesitation | 11 / 11 | 0 / 0 |
| Uncertain | 8 / 15 | 1 / 1 |
| Audible event label | 0 / 0 | 5 / 5 |
| No clear audible support | 0 / 0 | 3 / 3 |
| Total | 40 / 62 | 10 / 12 |

In 32 Q4 clips I could hear the full sequence (47 words). One small.en clip contained three audible words. Four laughter labels and one applause label describe real events. They count separately from spoken words. This selection favors easily aligned speech. Subtracting supported words from WER would ignore the unreviewed regions and the words the other model may have missed. There is no adjusted score, extrapolation or change to transcript cleanup.

## Selection and reproduction

Use a local joined TED WAV and the stock eight-lane builds from the [benchmark setup](ultra-m1/README.md#method). Run in the Blood directory with both models cached. Keep the generated transcripts private.

```sh
set -eu
work=$(mktemp -d)
manifest=../experiments/transcription_benchmarks/datasets/unified-v2/en-ted-ken-robinson.json
unset FSCRIPT_ULTRA_WIDE FSCRIPT_ULTRA_PARALLEL_LOAD
build/fscript "$TED" --model ultra --model-dir "$Q4" --lanes 8 -D --json --stdout --quiet > "$work/q4.json"
build/fscript "$TED" --model whisper-small.en --lanes 8 -D --json --stdout --quiet > "$work/small.json"
python3 bench_insertions.py "$manifest" "$TED" "$work/q4.json" "$work/small.json" > "$work/selection.json"
# Only for the M5 Max outputs recorded here
python3 bench_insertions.py "$manifest" "$TED" "$work/q4.json" "$work/small.json" --review ultra-ted-review.json
```

The [offline audit](bench_insertions.py) requests a backtrace from the [existing scorer](score.py). Only this mode uses a byte per alignment cell. The default scorer retains linear working memory. At each gap after a given number of reference words, compare the two sequences of inserted words. Of 95 differing gaps, keep only those where one model inserted words, both models matched two consecutive reference words on each side and neither inserted anything between the two left or the two right words. This excludes 45 gaps. Ties can change placement, especially around repeated words.

The approximate playback windows in seconds include context. To locate them I aligned a third local greedy transcript (torchaudio 2.8.0 WAV2VEC2_ASR_BASE_960H, 20 ms frames, 20 s stride, 2 s context) to the captions. I used neighboring matching words with 1.25 s padding and shortened three long windows around applause or laughter. That model supplied no verdicts. The check verifies the WAV, normalized reference, both raw text hashes, edit counts, every selected position, side and length, window bounds and allowed labels. Listening remains a separate step.

For an M1 rerun, stop after writing selection.json. Compare its hashes with the [M1 trials](ultra-m1/trials.jsonl) and review that selection independently. Only metadata should leave the device.
