//! One source's recognition schedule. Only the current audio tail is revisable.

use super::attribution::{self, Turn};
use crate::inference::InferenceOutcome;
use crate::transcript::timeline::{Cue, Record, RecordState, SourceId, SpeakerId};
use crate::types::{BenchmarkChunk, TranscriptSegment};
use anyhow::{bail, Context, Result};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::ops::Range;

const RATE: u64 = crate::SAMPLE_RATE as u64;
pub(super) const WINDOW: u64 = 8 * RATE;
const CADENCE: u64 = 2 * RATE;
pub(super) const CONTEXT: u64 = RATE / 2;
pub(super) const LABEL_CONTEXT: u64 = 2 * RATE;

/// Only the PCM reader may declare exact digital silence. An empty ASR
/// response is still Decoded and cannot bypass the confirmation gate.
pub(super) enum Recognition {
    Silence,
    Decoded(InferenceOutcome),
}

struct Cached {
    cues: Vec<Cue>,
    silence: bool,
}

pub(super) struct Schedule {
    source: SourceId,
    committed: Vec<Record>,
    draft: Vec<Record>,
    through: u64,
    observed: u64,
    has_text: bool,
    pub(super) fast_draft: bool,
    // Audio identity deliberately excludes speaker identity. Relabeling the
    // same samples cannot create another inference request.
    cache: HashMap<(u64, u64), Cached>,
    // Recognition of the same immutable audio saved by an interrupted run.
    restored: HashMap<(u64, u64), Vec<Cue>>,
    restored_through: u64,
    pub chunks: Vec<BenchmarkChunk>,
    pub seconds: f64,
    pub revision: u64,
    // Coalesced transport changes since publication, not a second transcript.
    pending: BTreeMap<String, Option<Record>>,
    published_draft: BTreeSet<String>,
}

impl Schedule {
    pub fn new(source: SourceId) -> Self {
        Self {
            source,
            committed: Vec::new(),
            draft: Vec::new(),
            through: 0,
            observed: 0,
            has_text: false,
            fast_draft: false,
            cache: HashMap::new(),
            restored: HashMap::new(),
            restored_through: 0,
            chunks: Vec::new(),
            seconds: 0.,
            revision: 0,
            pending: BTreeMap::new(),
            published_draft: BTreeSet::new(),
        }
    }
    /// Reuse committed words for windows with identical audio bounds. Speakers
    /// and boundaries are still decided by this run.
    pub fn resume(source: SourceId, interrupted: &[Record]) -> Self {
        let own = || interrupted.iter().filter(|r| r.source_id == source);
        let restored = own()
            .map(|r| ((r.input_start_frame, r.core_end_frame), r.cues.clone()))
            .collect();
        Self {
            restored_through: own().map(|r| r.core_end_frame).max().unwrap_or(0),
            restored,
            ..Self::new(source)
        }
    }

    /// Whether this run covers at least the audio of the earlier checkpoint.
    pub fn caught_up(&self) -> bool {
        self.through >= self.restored_through
    }

    /// Stable coverage is supplied by the caller. Commit only a closed speaker
    /// region or a complete eight-second window; Stop commits the short tail.
    /// Draft growth is paced by audio frames, never by polling frequency.
    pub fn advance(
        &mut self,
        available: u64,
        stable: u64,
        turns: &[Turn],
        finished: bool,
        mut decode: impl FnMut(u64, u64) -> Result<Recognition>,
    ) -> Result<bool> {
        if available < self.observed || stable > available {
            bail!("recognition schedule received an invalid audio cursor");
        }
        let cadence = if (self.observed > 0 || self.fast_draft) && !self.has_text {
            RATE
        } else {
            CADENCE
        };
        if !finished && available.saturating_sub(self.observed) < cadence {
            return Ok(false);
        }
        let previous = self.through;
        let committed_start = self.committed.len();
        let previous_draft = std::mem::take(&mut self.draft);
        while self.through < available {
            let end = available.min(self.through.saturating_add(WINDOW));
            let parts = self.partition(self.through, end, available, turns)?;
            let first = &parts[0];
            let closes = first.core_end_frame < end || end - self.through == WINDOW || finished;
            if !closes {
                break;
            }
            let mut span = first.clone();
            let silence = self.recognize(&mut span, &mut decode)?;
            if span.core_end_frame > stable && !silence {
                break;
            }
            span.state = RecordState::Committed;
            if let Some(old) = previous_draft.iter().find(|old| old.id == span.id) {
                span.revise_after(old)?;
            }
            self.through = span.core_end_frame;
            self.pending.insert(span.id.clone(), Some(span.clone()));
            self.committed.push(span);
        }
        let end = available.min(self.through.saturating_add(WINDOW));
        for mut span in self.partition(self.through, end, available, turns)? {
            self.recognize(&mut span, &mut decode)?;
            if let Some(old) = previous_draft.iter().find(|old| old.id == span.id) {
                span.revise_after(old)?;
            }
            if !previous_draft.iter().any(|old| old == &span) {
                self.pending.insert(span.id.clone(), Some(span.clone()));
            }
            self.draft.push(span);
        }
        for old in &previous_draft {
            if !self.committed[committed_start..]
                .iter()
                .chain(&self.draft)
                .any(|r| r.id == old.id)
            {
                if self.published_draft.contains(&old.id) {
                    self.pending.insert(old.id.clone(), None);
                } else {
                    self.pending.remove(&old.id);
                }
            }
        }
        // Retain only inputs referenced by this draft. Committed text owns its
        // decoded result; old previews never accumulate behind the cursor.
        let retained: BTreeSet<_> = self
            .draft
            .iter()
            .map(|span| (span.input_start_frame, span.core_end_frame))
            .collect();
        self.cache.retain(|key, _| retained.contains(key));
        self.observed = available;
        let changed = previous != self.through || previous_draft != self.draft;
        if changed {
            self.revision = self
                .revision
                .checked_add(1)
                .context("transcript timeline revision overflow")?;
        }
        Ok(changed)
    }

    fn partition(
        &self,
        start: u64,
        end: u64,
        timeline_end: u64,
        turns: &[Turn],
    ) -> Result<Vec<Record>> {
        if end <= start {
            return Ok(Vec::new());
        }
        let cue = TranscriptSegment {
            // Short-gap attribution needs both neighboring voices. Partition
            // with the same two-second label context used by the commit gate,
            // then clip; clipping first would move a silence midpoint whenever
            // a neighboring turn falls just outside this recognition window.
            start_s: start.saturating_sub(LABEL_CONTEXT) as f64 / RATE as f64,
            end_s: end.saturating_add(LABEL_CONTEXT).min(timeline_end) as f64 / RATE as f64,
            text: String::new(),
            speaker: None,
        };
        let mut records = Vec::new();
        for part in attribution::regions(&cue, turns) {
            let region_start = (part.start_s * RATE as f64).round() as u64;
            let first = region_start.max(start);
            let last = ((part.end_s * RATE as f64).round() as u64).min(end);
            if last > first {
                let speaker = part
                    .speaker
                    .as_deref()
                    .map(SpeakerId::from_label)
                    .transpose()?;
                let mut record = Record::new(self.source, first, last, speaker);
                record.input_start_frame = first.saturating_sub(CONTEXT).max(region_start);
                records.push(record);
            }
        }
        Ok(records)
    }

    fn recognize(
        &mut self,
        span: &mut Record,
        decode: &mut impl FnMut(u64, u64) -> Result<Recognition>,
    ) -> Result<bool> {
        let start = span.input_start_frame;
        let key = (start, span.core_end_frame);
        if let Some(cues) = self.restored.remove(&key) {
            self.has_text |= !cues.is_empty();
            self.cache.insert(
                key,
                Cached {
                    cues,
                    silence: false,
                },
            );
        }
        if !self.cache.contains_key(&key) {
            let cached = match decode(start, span.core_end_frame)? {
                Recognition::Silence => Cached {
                    cues: Vec::new(),
                    silence: true,
                },
                Recognition::Decoded(mut decoded) => {
                    self.has_text |= decoded.segments.iter().any(|s| !s.text.trim().is_empty());
                    self.seconds += decoded.transcribe_seconds;
                    for chunk in &mut decoded.chunks {
                        chunk.index = self.chunks.len();
                        self.chunks.push(chunk.clone());
                    }
                    Cached {
                        cues: decoded.segments.into_iter().map(Cue::from).collect(),
                        silence: false,
                    }
                }
            };
            self.cache.insert(key, cached);
        }
        span.cues = self.cache[&key].cues.clone();
        for segment in &mut span.cues {
            // The model heard left context. Preserve those timed overlaps so
            // the shared merger can remove repeated boundary words. Clipping
            // to the new window erases the evidence required by that merger.
            segment.start_s = segment.start_s.max(start as f64 / RATE as f64);
            segment.end_s = segment.end_s.min(span.core_end_frame as f64 / RATE as f64);
        }
        span.cues
            .retain(|s| s.end_s > s.start_s && !s.text.trim().is_empty());
        Ok(self.cache[&key].silence)
    }

    #[cfg(test)]
    pub fn segments(&self) -> Vec<TranscriptSegment> {
        let mut output = Vec::new();
        for span in self.committed.iter().chain(&self.draft) {
            crate::transcript::merge_transcript_segments(&mut output, span.segments());
        }
        output
    }

    pub fn committed_seconds(&self) -> f64 {
        self.through as f64 / RATE as f64
    }

    pub fn records(&self) -> impl Iterator<Item = &Record> {
        self.committed.iter().chain(&self.draft)
    }

    /// Identity is metadata. Never read audio or call the speech engine here.
    /// A coarse cue crossing different/unknown voices remains unattributed.
    pub fn take_changes(&mut self) -> (Vec<Record>, Vec<String>) {
        let mut upsert = Vec::new();
        let mut remove = Vec::new();
        for (id, record) in std::mem::take(&mut self.pending) {
            match record {
                Some(record) => upsert.push(record),
                None => remove.push(id),
            }
        }
        self.published_draft = self.draft.iter().map(|r| r.id.clone()).collect();
        (upsert, remove)
    }

    fn affected_committed(&self, changed: &Range<u64>) -> Range<usize> {
        // Attribution consults two seconds around each cue; recognition cues
        // can begin half a second before their record's core. Include both.
        let first = changed.start.saturating_sub(LABEL_CONTEXT);
        let last = changed.end.saturating_add(LABEL_CONTEXT + CONTEXT);
        let start = self
            .committed
            .partition_point(|r| r.core_end_frame <= first);
        let end = self
            .committed
            .partition_point(|r| r.core_start_frame < last);
        start..end.max(start)
    }

    pub fn relabel(
        &mut self,
        available: u64,
        turns: &[Turn],
        changed_frames: Range<u64>,
    ) -> Result<bool> {
        let affected = self.affected_committed(&changed_frames);
        // The draft is bounded to eight seconds; committed history is selected
        // with two binary searches rather than traversed on every SDK reply.
        let identities: Result<Vec<_>> = self.committed[affected.clone()]
            .iter()
            .chain(&self.draft)
            .map(|record| {
                let ranges: Vec<_> = if record.cues.is_empty() {
                    vec![(record.core_start_frame, record.core_end_frame)]
                } else {
                    record
                        .cues
                        .iter()
                        .map(|cue| {
                            (
                                (cue.start_s * RATE as f64).round() as u64,
                                (cue.end_s * RATE as f64).round() as u64,
                            )
                        })
                        .collect()
                };
                let mut identity = None;
                for (first, last) in ranges {
                    let parts = self.partition(first, last, available, turns)?;
                    if parts.len() != 1 || parts[0].speaker_id.is_none() {
                        return Ok(None);
                    }
                    let incoming = parts[0].speaker_id;
                    if identity.is_some() && identity != incoming {
                        return Ok(None);
                    }
                    identity = incoming;
                }
                Ok(identity)
            })
            .collect();
        let mut changed = false;
        for (record, identity) in self.committed[affected]
            .iter_mut()
            .chain(&mut self.draft)
            .zip(identities?)
        {
            if record.speaker_id != identity {
                let mut revised = record.clone();
                revised.speaker_id = identity;
                revised.revise_after(record)?;
                self.pending
                    .insert(revised.id.clone(), Some(revised.clone()));
                *record = revised;
                changed = true;
            }
        }
        if changed {
            self.revision = self
                .revision
                .checked_add(1)
                .context("transcript timeline revision overflow")?;
        }
        Ok(changed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decoded(start: u64, end: u64) -> Result<Recognition> {
        Ok(Recognition::Decoded(InferenceOutcome {
            segments: vec![TranscriptSegment {
                start_s: start as f64 / RATE as f64,
                end_s: end as f64 / RATE as f64,
                text: format!("audio {start} through {end}"),
                speaker: None,
            }],
            ..Default::default()
        }))
    }

    #[test]
    fn label_only_revision_reuses_identical_audio() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        let mut requests = Vec::new();
        let mut recognize = |start, end| {
            requests.push((start, end));
            decoded(start, end)
        };
        schedule
            .advance(2 * RATE, 0, &[], false, &mut recognize)
            .unwrap();
        assert_eq!(schedule.committed_seconds(), 0.);
        let turns = [Turn {
            start_s: 0.,
            end_s: 2.,
            speaker: "Speaker 1".into(),
        }];
        schedule
            .advance(2 * RATE, 2 * RATE, &turns, true, &mut recognize)
            .unwrap();
        assert_eq!(schedule.committed_seconds(), 2.);
        assert_eq!(requests, vec![(0, 2 * RATE)]);
        assert_eq!(schedule.segments()[0].speaker.as_deref(), Some("Speaker 1"));
        assert!(schedule.cache.is_empty());
    }

    #[test]
    fn polling_cannot_schedule_more_inference() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        let mut calls = 0;
        for _ in 0..1000 {
            schedule
                .advance(3 * RATE, RATE, &[], false, |a, b| {
                    calls += 1;
                    decoded(a, b)
                })
                .unwrap();
        }
        assert_eq!(calls, 1);
        assert_eq!(schedule.through, 0);
    }

    #[test]
    fn empty_asr_output_is_not_proof_of_silent_pcm() {
        let mut schedule = Schedule::new(SourceId::System);
        let turns = [Turn {
            start_s: 0.,
            end_s: 14.6,
            speaker: "Speaker 1".into(),
        }];
        schedule
            .advance(16 * RATE, 12 * RATE, &turns, false, |_, _| {
                Ok(Recognition::Decoded(InferenceOutcome::default()))
            })
            .unwrap();
        assert!(schedule.through <= 12 * RATE);
    }

    #[test]
    fn verified_silent_prefix_cannot_hide_new_speech_behind_speaker_confirmation() {
        let mut schedule = Schedule::new(SourceId::System);
        let first = [Turn {
            start_s: 0.,
            end_s: 14.6,
            speaker: "Speaker 1".into(),
        }];
        let later = [
            Turn {
                start_s: 0.,
                end_s: 15.7,
                speaker: "Speaker 1".into(),
            },
            Turn {
                start_s: 15.7,
                end_s: 18.,
                speaker: "Speaker 2".into(),
            },
        ];
        let mut audio = |start, end| {
            if end <= 16 * RATE {
                Ok(Recognition::Silence)
            } else {
                decoded(start, end)
            }
        };
        schedule
            .advance(16 * RATE, 12 * RATE, &first, false, &mut audio)
            .unwrap();
        schedule
            .advance(18 * RATE, 14 * RATE, &later, false, &mut audio)
            .unwrap();
        assert!(
            schedule
                .records()
                .any(|r| r.cues.iter().any(|c| c.end_s >= 18.)),
            "verified silent audio held the current speech outside the draft"
        );
    }

    #[test]
    fn unpublished_repartitioned_drafts_do_not_emit_unknown_removals() {
        let mut schedule = Schedule::new(SourceId::System);
        for (available, boundary) in [(10, 3), (12, 4), (14, 5)] {
            let turns = [
                Turn {
                    start_s: 0.,
                    end_s: boundary as f64,
                    speaker: "Speaker 1".into(),
                },
                Turn {
                    start_s: boundary as f64,
                    end_s: available as f64,
                    speaker: "Speaker 2".into(),
                },
            ];
            schedule
                .advance(available * RATE, 0, &turns, false, decoded)
                .unwrap();
        }
        let (upsert, remove) = schedule.take_changes();
        assert!(remove.is_empty());
        assert_eq!(upsert.len(), 2);
        assert!(upsert.iter().any(|r| r.id == "system:80000"));
        assert_eq!(
            upsert.iter().map(|r| &r.id).collect::<BTreeSet<_>>(),
            schedule.records().map(|r| &r.id).collect()
        );
    }

    #[test]
    fn coalesced_record_changes_reconstruct_the_authoritative_timeline() {
        use crate::transcript::timeline::{ChangeSet, Snapshot, SourceFrames};
        for publish_every in 1..=11 {
            let mut schedule = Schedule::new(SourceId::Microphone);
            let mut client = Snapshot::new(0, [0, 0], Vec::new(), true).unwrap();
            let mut reading = crate::transcript::live::LiveView::new(true);
            for second in 1..=64 {
                let end = second * RATE;
                let turns = if second < 6 {
                    Vec::new()
                } else {
                    vec![
                        Turn {
                            start_s: 0.,
                            end_s: 17.,
                            speaker: "Speaker 1".into(),
                        },
                        Turn {
                            start_s: 17.,
                            end_s: 64.,
                            speaker: "Speaker 2".into(),
                        },
                    ]
                };
                schedule
                    .advance(end, end.saturating_sub(2 * RATE), &turns, false, decoded)
                    .unwrap();
                schedule.relabel(end, &turns, 0..end).unwrap();
                if second % publish_every != 0 && second != 64 {
                    continue;
                }
                let (upsert, remove) = schedule.take_changes();
                let changes = ChangeSet {
                    version: 1,
                    base_revision: client.revision,
                    revision: schedule.revision,
                    clean_output: true,
                    source_frames: SourceFrames::new([end, 0]),
                    upsert,
                    remove,
                };
                changes.apply(&mut client).unwrap();
                reading.update(&changes).unwrap();
                assert_eq!(reading.view, client.projection().unwrap().conversation);
                let expected = Snapshot::new(
                    schedule.revision,
                    [end, 0],
                    schedule.records().cloned().collect(),
                    true,
                )
                .unwrap();
                assert_eq!(
                    client, expected,
                    "publication interval {publish_every} at {second}"
                );
                assert!(schedule.take_changes().0.is_empty());
            }
        }
    }

    #[test]
    fn bounded_relabel_matches_full_history_for_random_local_identity_changes() {
        let mut seed = 731u64;
        let duration = 240 * RATE;
        for _ in 0..1000 {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            let first = seed % (duration - RATE);
            let last = (first + RATE + seed.rotate_left(17) % (9 * RATE)).min(duration);
            let original = [Turn {
                start_s: 0.,
                end_s: duration as f64 / RATE as f64,
                speaker: "Speaker 1".into(),
            }];
            let revised = [
                Turn {
                    start_s: 0.,
                    end_s: first as f64 / RATE as f64,
                    speaker: "Speaker 1".into(),
                },
                Turn {
                    start_s: first as f64 / RATE as f64,
                    end_s: last as f64 / RATE as f64,
                    speaker: "Speaker 2".into(),
                },
                Turn {
                    start_s: last as f64 / RATE as f64,
                    end_s: duration as f64 / RATE as f64,
                    speaker: "Speaker 1".into(),
                },
            ];
            let mut bounded = Schedule::new(SourceId::System);
            let mut reference = Schedule::new(SourceId::System);
            for schedule in [&mut bounded, &mut reference] {
                schedule
                    .advance(duration, duration - 2 * RATE, &original, false, decoded)
                    .unwrap();
            }
            let changed = bounded.relabel(duration, &revised, first..last).unwrap();
            let expected = reference.relabel(duration, &revised, 0..duration).unwrap();
            assert_eq!(changed, expected);
            assert_eq!(bounded.revision, reference.revision);
            assert_eq!(
                bounded.records().collect::<Vec<_>>(),
                reference.records().collect::<Vec<_>>()
            );
        }
    }

    #[test]
    fn late_local_labels_do_not_visit_hours_of_committed_records() {
        let duration = 8 * 3600 * RATE;
        let mut schedule = Schedule::new(SourceId::Microphone);
        schedule
            .advance(duration, duration, &[], true, decoded)
            .unwrap();
        let end = 4 * 3600 * RATE;
        let affected = schedule.affected_committed(&(end..end + RATE));
        assert!(affected.start > 1700);
        assert!(
            affected.len() <= 3,
            "visited {} old records",
            affected.len()
        );
        assert_eq!(schedule.records().count(), 3600);
    }

    #[test]
    fn delayed_identity_revises_existing_words_without_another_recognition_request() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        let mut calls = 0;
        schedule
            .advance(2 * RATE, 0, &[], false, |a, b| {
                calls += 1;
                decoded(a, b)
            })
            .unwrap();
        let original = schedule.records().next().unwrap().clone();
        let turns = [Turn {
            start_s: 0.,
            end_s: 2.,
            speaker: "Speaker 1".into(),
        }];
        assert!(schedule.relabel(2 * RATE, &turns, 0..2 * RATE).unwrap());
        let revised = schedule.records().next().unwrap();
        assert_eq!(revised.id, original.id);
        assert_eq!(revised.cues, original.cues);
        assert_eq!(revised.input_start_frame, original.input_start_frame);
        assert_eq!(revised.revision, original.revision + 1);
        assert_eq!(
            revised.speaker_id,
            Some(SpeakerId::from_label("Speaker 1").unwrap())
        );
        assert!(!schedule.relabel(2 * RATE, &turns, 0..2 * RATE).unwrap());
        assert_eq!(calls, 1);
        assert_eq!(schedule.seconds, 0.);
    }

    #[test]
    fn identity_rename_cannot_change_a_cached_audio_input_range() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        let initial = [Turn {
            start_s: 0.,
            end_s: 20.,
            speaker: "Speaker 1".into(),
        }];
        let renamed = [Turn {
            start_s: 0.,
            end_s: 20.,
            speaker: "Speaker 2".into(),
        }];
        let mut reads = Vec::new();
        let mut recognize = |first, last| {
            reads.push((first, last));
            decoded(first, last)
        };
        schedule
            .advance(10 * RATE, 8 * RATE, &initial, false, &mut recognize)
            .unwrap();
        schedule
            .advance(10 * RATE, 10 * RATE, &renamed, true, &mut recognize)
            .unwrap();
        assert_eq!(reads, vec![(0, 8 * RATE), (8 * RATE - CONTEXT, 10 * RATE)]);
    }

    #[test]
    fn metadata_cannot_guess_word_ownership_in_a_coarse_multi_voice_cue() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        schedule
            .advance(4 * RATE, 4 * RATE, &[], true, decoded)
            .unwrap();
        let before = schedule.records().next().unwrap().clone();
        let turns = [
            Turn {
                start_s: 0.,
                end_s: 2.,
                speaker: "Speaker 1".into(),
            },
            Turn {
                start_s: 2.,
                end_s: 4.,
                speaker: "Speaker 2".into(),
            },
        ];
        assert!(!schedule.relabel(4 * RATE, &turns, 0..4 * RATE).unwrap());
        let after = schedule.records().next().unwrap();
        assert_eq!(after, &before);
        assert_eq!(after.state, RecordState::Committed);
    }

    #[test]
    fn paced_and_complete_audio_use_identical_committed_regions() {
        let turns = [
            Turn {
                start_s: 0.,
                end_s: 7.,
                speaker: "Speaker 1".into(),
            },
            Turn {
                start_s: 7.,
                end_s: 14.,
                speaker: "Speaker 2".into(),
            },
            Turn {
                start_s: 14.,
                end_s: 20.,
                speaker: "Speaker 1".into(),
            },
        ];
        let mut live = Schedule::new(SourceId::Microphone);
        for second in 1..=20 {
            live.advance(
                second * RATE,
                (second * RATE).saturating_sub(2 * RATE),
                &turns,
                false,
                decoded,
            )
            .unwrap();
        }
        live.advance(20 * RATE, 20 * RATE, &turns, true, decoded)
            .unwrap();
        let mut complete = Schedule::new(SourceId::Microphone);
        complete
            .advance(20 * RATE, 20 * RATE, &turns, true, decoded)
            .unwrap();
        assert_eq!(live.segments(), complete.segments());
        assert_eq!(
            live.committed
                .iter()
                .map(|s| (s.core_start_frame, s.core_end_frame))
                .collect::<Vec<_>>(),
            vec![(0, 7 * RATE), (7 * RATE, 14 * RATE), (14 * RATE, 20 * RATE)]
        );
    }

    #[test]
    fn recognition_context_preserves_overlap_for_boundary_word_merging() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        schedule
            .advance(16 * RATE, 16 * RATE, &[], true, |start, end| {
                let Recognition::Decoded(mut result) = decoded(start, end)? else {
                    unreachable!()
                };
                result.segments[0].text = if start == 0 {
                    "we finished the proposal"
                } else {
                    "the proposal before Friday"
                }
                .into();
                Ok(Recognition::Decoded(result))
            })
            .unwrap();
        let segments = schedule.segments();
        assert_eq!(segments.len(), 1);
        assert_eq!(segments[0].text, "we finished the proposal before Friday");
        assert_eq!((segments[0].start_s, segments[0].end_s), (0., 16.));
    }

    #[test]
    fn fast_draft_starts_at_one_second_then_uses_steady_cadence() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        schedule.fast_draft = true;
        let mut ends = vec![];
        for step in 1..=30 {
            schedule
                .advance(step * RATE / 10, 0, &[], false, |a, b| {
                    ends.push(b);
                    decoded(a, b)
                })
                .unwrap();
        }
        assert_eq!(ends, vec![RATE, 3 * RATE]);
    }

    #[test]
    fn empty_opening_retries_on_new_audio_before_using_steady_cadence() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        let mut ends = Vec::new();
        for second in 1..=7 {
            schedule
                .advance(
                    second * RATE,
                    (second * RATE).saturating_sub(2 * RATE),
                    &[],
                    false,
                    |start, end| {
                        ends.push(end / RATE);
                        if end < 5 * RATE {
                            Ok(Recognition::Decoded(InferenceOutcome::default()))
                        } else {
                            decoded(start, end)
                        }
                    },
                )
                .unwrap();
        }
        assert_eq!(ends, vec![2, 3, 4, 5, 7]);
    }

    #[test]
    fn speaker_gap_partition_keeps_neighbors_outside_the_recognition_window() {
        let schedule = Schedule::new(SourceId::Microphone);
        let turns = [
            Turn {
                start_s: 0.,
                end_s: 7.5,
                speaker: "Speaker 1".into(),
            },
            Turn {
                start_s: 9.,
                end_s: 20.,
                speaker: "Speaker 2".into(),
            },
        ];
        let parts = schedule
            .partition(8 * RATE, 16 * RATE, 20 * RATE, &turns)
            .unwrap();
        assert_eq!(
            parts
                .iter()
                .map(|p| (
                    p.core_start_frame,
                    p.core_end_frame,
                    p.speaker_id.map(SpeakerId::label)
                ))
                .collect::<Vec<_>>(),
            vec![
                (8 * RATE, 8 * RATE + RATE / 4, Some("Speaker 1".to_owned())),
                (8 * RATE + RATE / 4, 16 * RATE, Some("Speaker 2".to_owned()))
            ]
        );
    }

    #[test]
    fn property_bounded_speaker_partition_matches_full_timeline() {
        let schedule = Schedule::new(SourceId::Microphone);
        let mut seed = 8193u64;
        for _ in 0..1000 {
            let mut next = || {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
                seed
            };
            let turns: Vec<_> = (0..10)
                .map(|i| {
                    let start_s = (next() % 260) as f64 / 10.;
                    Turn {
                        start_s,
                        end_s: start_s + (next() % 30 + 1) as f64 / 10.,
                        speaker: format!("Speaker {}", i % 3 + 1),
                    }
                })
                .collect();
            let first = (next() % (22 * RATE)) / 800 * 800;
            let last = first + WINDOW;
            let bounded = schedule.partition(first, last, 30 * RATE, &turns).unwrap();
            let whole = attribution::regions(
                &TranscriptSegment {
                    start_s: 0.,
                    end_s: 30.,
                    text: String::new(),
                    speaker: None,
                },
                &turns,
            );
            for frame in (first + 1..last).step_by(RATE as usize / 10) {
                let instant = frame as f64 / RATE as f64;
                let expected = whole
                    .iter()
                    .find(|r| r.start_s <= instant && r.end_s > instant)
                    .unwrap();
                let actual = bounded
                    .iter()
                    .find(|r| r.core_start_frame <= frame && r.core_end_frame > frame)
                    .unwrap();
                assert_eq!(
                    actual.speaker_id.map(SpeakerId::label),
                    expected.speaker,
                    "partition changed at {instant}"
                );
            }
        }
    }

    #[test]
    fn property_committed_prefix_is_immutable_and_draft_and_cache_are_bounded() {
        let mut schedule = Schedule::new(SourceId::Microphone);
        let mut seed = 231u64;
        let mut at = 0;
        let mut requests = BTreeSet::new();
        for _ in 0..1200 {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            at += 1 + seed % (RATE / 2);
            let prefix: Vec<_> = schedule
                .committed
                .iter()
                .flat_map(Record::segments)
                .collect();
            schedule
                .advance(at, at.saturating_sub(2 * RATE), &[], false, |a, b| {
                    assert!(requests.insert((a, b)), "same input decoded twice");
                    assert!(b - a <= WINDOW + CONTEXT);
                    decoded(a, b)
                })
                .unwrap();
            assert!(at - schedule.through <= WINDOW + 2 * RATE + CADENCE);
            assert!(schedule.cache.len() <= 1);
            let current: Vec<_> = schedule
                .committed
                .iter()
                .flat_map(Record::segments)
                .collect();
            assert_eq!(&current[..prefix.len()], prefix);
        }
        schedule.advance(at, at, &[], true, decoded).unwrap();
        assert_eq!(schedule.through, at);
        assert!(schedule.draft.is_empty());
        assert!(schedule.cache.is_empty());
    }
}
