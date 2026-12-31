# Fast Transcript 1.3.0 design decisions

These choices fill in details left open in the feature requests. The alternatives are design options considered during this work. Only rows linked to measurements represent performance comparisons. This is a local developer build.

## Finding and correcting speech

| Decision | Current choice | Other options | Tradeoff |
|---|---|---|---|
| Library search | Scan local documents on demand and show one literal match per item. | Persistent full-text index, semantic search, a result for every match. | No second copy of private text or stale index. Large libraries may open slowly and paraphrases can be missed. |
| Reviewing edits | Favor a separate reviewed copy and keep the original transcript. | Edit in place or store a full version history. | The original survives retranscription. Only the latest reviewed state is kept automatically. |
| Conflicting edits | Confirm before discarding a passage and reject saves if its document changed. | Autosave each keystroke or merge concurrent edits. | Extra confirmation protects corrections. Resolving concurrent changes requires reopening the document. |
| Speaker corrections | Rename one passage or every occurrence in the document. Equal labels merge. | A global voice directory, voice enrollment or a separate merge wizard. | Avoids storing biometric profiles. Names do not carry over automatically. |
| Splitting | Suggest a boundary after five minutes without recognized words. Keep both parts in source time and leave audio with the parent. | Automatically cut during a gap, reset timestamps, or duplicate audio into each part. | A recognition failure cannot silently cut the recording. Parts depend on the original for audio. |
| Playback controls | Start from a selected paragraph with both channels at 1×. Offer individual channels and five speeds from 0.75× to 2×. | Play on a single click, highlight each word or display a waveform. | Text selection stays quiet and the timing reflects the available evidence. Some paragraphs share a cue. |
| Playback size | Fetch one minute of recorded sound at a time. | Load the whole call or implement a continuous streaming player. | Bounded memory. A pause is possible between windows. |

## Privacy and daily use

| Decision | Current choice | Other options | Tradeoff |
|---|---|---|---|
| Asking about meetings | Preview up to eight matching excerpts, at most three per meeting and 600 characters per passage. Send only after choosing an agent. | Send whole meetings, keep a remote index or use a local language model. | Limits disclosure and gives other meetings room. The relevant detail may fall outside the excerpt. |
| Evidence | Require an excerpt ID and an exact quote for each claim. Link to the source time. | Unchecked answers, timestamp-only references or fuzzy quote matching. | Detects invented quotations. A genuine quote can still be misinterpreted. |
| Notes | Provide meeting, lecture, business, interview and technical templates. Regenerate explicitly after edits. | Automatic regeneration, a blank prompt or an editable template editor. | Predictable agent use. Older notes can become stale. |
| Spelling | Use local whole-word substitutions, longest match first, without cascading. | Bias the model during recognition or send text to an agent for cleanup. | Predictable across engines. Ambiguous phrases can change unintentionally and phrases across cue boundaries can be missed. |
| Recording feedback | Show the current devices and independently saved track positions. Keep hardware identifiers out of the saved document. | A single running timer, volume meters or stored hardware history. | A device name alone cannot establish successful capture. Idle system output can be legitimate. |
| Dictation | Load during the hold, reuse the engine, then recognize and paste once on release. | Keep the model loaded from launch or paste partial words continuously. | Avoids idle model loading and live edits inside another app. A short first hold can still incur startup delay. |
| Batch jobs | Persist a serial local queue with a shared model. Pause between files and restart interrupted files. | Parallel imports, per-chunk checkpoints or a watched folder. | Controls memory and makes retries predictable. A long file delays pause. |
| Retention | Filter by age and let the user choose a verified backup or archive. Keep local text searchable. | Automatic deletion on a timer, immediate audio deletion or cloud sync. | Prevents silent expiry. Space savings depend on selecting an external destination and keeping the backup accessible. |
| Updates | Check stable Mac releases on request and open the matching release page. | Poll in the background or replace the app automatically. | No startup network call. Installation remains manual. |
| Packaging | Provide a disk image with an Applications shortcut, a ZIP and checksums. Use the existing local signing identity for this build. | ZIP alone, a privileged installer package or a public store submission. | Supports local testing and rollback. Public delivery still needs Apple credentials and notarization. |

## Performance and evaluation

| Decision | Current choice | Other options | Tradeoff |
|---|---|---|---|
| Audio transfer | Buffer 64 KiB of PCM writes for files and dictation. Keep the normal meeting transfer until noisy speech improves. | Per-sample writes or a new shared-memory protocol. | Removes most small writes without changing the wire format. |
| Live preview | Keep the usual two-second first attempt. Test a one-second attempt with larger catch-up reads separately. | Enable the earlier path for everyone or switch the speech model. | Warm updates improved in some trials. Startup and final results varied. |
| Speaker timing | Test one-voice timing tolerance in a separate evaluation. Keep uncertain labels blank in the app. | Assign by majority duration or replace the speaker model. | The diagnostic helps isolate timing errors. It needs independent recordings before it can justify automatic labels. |
| Speech references | Compare publisher and automatic captions separately. Use known voices for echo, interruptions and noise. | Combine every source in one score or treat translations as verbatim speech. | Separates caption disagreement from speaker mistakes. Constructed interruptions do not reproduce a whole room. |

See [caption and dictation results](benchmarks/roadmap-performance.md), [live speech and speaker results](benchmarks/live-speech-trials.md), [desktop controls](desktop.md#local-library-and-transcript-review) and [packaging](macos-distribution.md#disk-images-and-updates).
