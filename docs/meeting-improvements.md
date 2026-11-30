# Meeting usability improvements

Follow-up to the first real meeting trial. Finish each item before starting the
next; preserve shared noninteractive CLI behavior and document changes with code.

| Order | Improvement | Status |
| --- | --- | --- |
| 1 | One reading transcript instead of repeated microphone/system text | Complete; shared CLI/native acceptance passed. |
| 2 | Readable paragraphs, broken by speaker, pause or length | Pending. |
| 3 | Follow live text; detach on scrolling up and reattach at the bottom | Pending. |
| 4 | One app installation and running instance | Pending. |
| 5 | Real-time individual speaker separation | Pending; inspect available local diarization execution paths before implementation. |

## One reading transcript

Meeting documents retain their original `text` and source-labeled `segments` as
channel evidence. The optional `conversation` object contains `text` and `segments`
for reading. Live `update` events carry the same object. The desktop, transcript
exports and agent notes use this shared Rust view. JSON retains both views;
source audio and original segment timestamps are not overwritten. Exporting an
older `local-meeting-channels` document derives the view without retranscription
or modifying the source file. Notes apply that same derivation to older inputs.

The merge suppresses only cross-channel near-duplicates: at least four normalized
words, 90% ordered word agreement with the shorter segment, and overlap covering
at least half the shorter time interval. The fuller segment wins; equal lengths
prefer direct system audio. Short replies, same-channel repetitions, nonoverlapping
speech and distinct statements remain. Matching is bounded to 512 words per
segment; larger segments are retained. This is conservative text reconciliation,
not acoustic echo cancellation or proof of a person's identity. No channel name
is presented as a speaker identity in the reading view. Ambiguous duplicates can
remain, and coincident very similar speech can be merged; channel JSON and audio
remain available for review.

This first step retains segment boundaries. Paragraph layout and actual individual
speaker labels are the next independent steps.

## Unified transcript validation

The screenshot regression and 1,000 channel-order/Unicode property cases pass.
Process E2E verifies one live reading view before Stop, preserved channel evidence,
independent single-track batch agreement, saved-session replay, legacy exports in
all human formats, and identical deduplicated agent input. The 47 affected meeting,
export and notes checks passed; two process-inspection assertions required a
rerun outside the sandbox because `ps` was denied. All native client/presenter
checks and the isolated Rust regression passed. Tests use explicit audio/model
fixtures; they do not claim acoustic echo cancellation or new native capture coverage.
