//! One source's recognition schedule. Only the current audio tail is revisable.

use super::attribution::{self, Turn};
use crate::inference::InferenceOutcome;
use crate::types::{BenchmarkChunk, TranscriptSegment};
use anyhow::{bail, Result};
use std::collections::{BTreeSet, HashMap};

const RATE: u64 = crate::SAMPLE_RATE as u64;
pub(super) const WINDOW: u64 = 8 * RATE;
const CADENCE: u64 = 2 * RATE;
pub(super) const CONTEXT: u64 = RATE / 2;
pub(super) const LABEL_CONTEXT: u64 = 2 * RATE;

#[derive(Clone)]
struct Span {
    start: u64,
    end: u64,
    speaker: Option<String>,
    segments: Vec<TranscriptSegment>,
}

#[derive(Default)]
pub(super) struct Schedule {
    committed: Vec<Span>,
    draft: Vec<Span>,
    through: u64,
    observed: u64,
    has_text: bool,
    // Audio identity deliberately excludes speaker identity. Relabeling the
    // same samples cannot create another inference request.
    cache: HashMap<(u64, u64), Vec<TranscriptSegment>>,
    pub chunks: Vec<BenchmarkChunk>,
    pub seconds: f64,
}

impl Schedule {
    /// Stable coverage is supplied by the caller. Commit only a closed speaker
    /// region or a complete eight-second window; Stop commits the short tail.
    /// Draft growth is paced by audio frames, never by polling frequency.
    pub fn advance(
        &mut self,
        available: u64,
        stable: u64,
        turns: &[Turn],
        finished: bool,
        mut decode: impl FnMut(u64, u64) -> Result<InferenceOutcome>,
    ) -> Result<bool> {
        if available < self.observed || stable > available {
            bail!("recognition schedule received an invalid audio cursor");
        }
        let cadence = if self.observed > 0 && !self.has_text {
            RATE
        } else {
            CADENCE
        };
        if !finished && available.saturating_sub(self.observed) < cadence {
            return Ok(false);
        }
        let previous = self.through;
        self.draft.clear();
        while self.through < available {
            let end = available.min(self.through.saturating_add(WINDOW));
            let parts = self.partition(self.through, end, available, turns);
            let first = &parts[0];
            let closes = first.end < end || end - self.through == WINDOW || finished;
            if !closes || first.end > stable {
                break;
            }
            let mut span = first.clone();
            self.recognize(&mut span, &mut decode)?;
            self.through = span.end;
            self.committed.push(span);
        }
        let end = available.min(self.through.saturating_add(WINDOW));
        for mut span in self.partition(self.through, end, available, turns) {
            self.recognize(&mut span, &mut decode)?;
            self.draft.push(span);
        }
        // Retain only inputs referenced by this draft. Committed text owns its
        // decoded result; old previews never accumulate behind the cursor.
        let retained: BTreeSet<_> = self
            .draft
            .iter()
            .map(|span| (self.read_start(span), span.end))
            .collect();
        self.cache.retain(|key, _| retained.contains(key));
        self.observed = available;
        Ok(previous != self.through || !self.draft.is_empty() || finished)
    }

    fn partition(&self, start: u64, end: u64, timeline_end: u64, turns: &[Turn]) -> Vec<Span> {
        if end <= start {
            return Vec::new();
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
        attribution::regions(&cue, turns)
            .into_iter()
            .filter_map(|part| {
                let start = ((part.start_s * RATE as f64).round() as u64).max(start);
                let end = ((part.end_s * RATE as f64).round() as u64).min(end);
                (end > start).then_some(Span {
                    start,
                    end,
                    speaker: part.speaker,
                    segments: Vec::new(),
                })
            })
            .collect()
    }

    fn read_start(&self, span: &Span) -> u64 {
        if self
            .committed
            .last()
            .is_some_and(|last| last.end == span.start && last.speaker == span.speaker)
        {
            span.start.saturating_sub(CONTEXT)
        } else {
            span.start
        }
    }

    fn recognize(
        &mut self,
        span: &mut Span,
        decode: &mut impl FnMut(u64, u64) -> Result<InferenceOutcome>,
    ) -> Result<()> {
        let start = self.read_start(span);
        let key = (start, span.end);
        if !self.cache.contains_key(&key) {
            let mut decoded = decode(start, span.end)?;
            self.has_text |= decoded.segments.iter().any(|s| !s.text.trim().is_empty());
            self.seconds += decoded.transcribe_seconds;
            for chunk in &mut decoded.chunks {
                chunk.index = self.chunks.len();
                self.chunks.push(chunk.clone());
            }
            self.cache.insert(key, decoded.segments);
        }
        span.segments = self.cache[&key].clone();
        for segment in &mut span.segments {
            // The model heard left context. Preserve those timed overlaps so
            // the shared merger can remove repeated boundary words. Clipping
            // to the new window erases the evidence required by that merger.
            segment.start_s = segment.start_s.max(start as f64 / RATE as f64);
            segment.end_s = segment.end_s.min(span.end as f64 / RATE as f64);
            segment.speaker.clone_from(&span.speaker);
        }
        span.segments
            .retain(|s| s.end_s > s.start_s && !s.text.trim().is_empty());
        Ok(())
    }

    pub fn segments(&self) -> Vec<TranscriptSegment> {
        let mut output = Vec::new();
        for span in self.committed.iter().chain(&self.draft) {
            crate::transcript::merge_transcript_segments(&mut output, span.segments.clone());
        }
        output
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decoded(start: u64, end: u64) -> Result<InferenceOutcome> {
        Ok(InferenceOutcome {
            segments: vec![TranscriptSegment {
                start_s: start as f64 / RATE as f64,
                end_s: end as f64 / RATE as f64,
                text: format!("audio {start} through {end}"),
                speaker: None,
            }],
            ..Default::default()
        })
    }

    #[test]
    fn label_only_revision_reuses_identical_audio() {
        let mut schedule = Schedule::default();
        let mut requests = Vec::new();
        let mut recognize = |start, end| {
            requests.push((start, end));
            decoded(start, end)
        };
        schedule
            .advance(2 * RATE, 0, &[], false, &mut recognize)
            .unwrap();
        let turns = [Turn {
            start_s: 0.,
            end_s: 2.,
            speaker: "Speaker 1".into(),
        }];
        schedule
            .advance(2 * RATE, 2 * RATE, &turns, true, &mut recognize)
            .unwrap();
        assert_eq!(requests, vec![(0, 2 * RATE)]);
        assert_eq!(schedule.segments()[0].speaker.as_deref(), Some("Speaker 1"));
        assert!(schedule.cache.is_empty());
    }

    #[test]
    fn polling_cannot_schedule_more_inference() {
        let mut schedule = Schedule::default();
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
        let mut live = Schedule::default();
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
        let mut complete = Schedule::default();
        complete
            .advance(20 * RATE, 20 * RATE, &turns, true, decoded)
            .unwrap();
        assert_eq!(live.segments(), complete.segments());
        assert_eq!(
            live.committed
                .iter()
                .map(|s| (s.start, s.end))
                .collect::<Vec<_>>(),
            vec![(0, 7 * RATE), (7 * RATE, 14 * RATE), (14 * RATE, 20 * RATE)]
        );
    }

    #[test]
    fn recognition_context_preserves_overlap_for_boundary_word_merging() {
        let mut schedule = Schedule::default();
        schedule
            .advance(16 * RATE, 16 * RATE, &[], true, |start, end| {
                let mut result = decoded(start, end)?;
                result.segments[0].text = if start == 0 {
                    "we finished the proposal"
                } else {
                    "the proposal before Friday"
                }
                .into();
                Ok(result)
            })
            .unwrap();
        let segments = schedule.segments();
        assert_eq!(segments.len(), 1);
        assert_eq!(segments[0].text, "we finished the proposal before Friday");
        assert_eq!((segments[0].start_s, segments[0].end_s), (0., 16.));
    }

    #[test]
    fn empty_opening_retries_on_new_audio_before_using_steady_cadence() {
        let mut schedule = Schedule::default();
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
                            Ok(InferenceOutcome::default())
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
        let schedule = Schedule::default();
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
        let parts = schedule.partition(8 * RATE, 16 * RATE, 20 * RATE, &turns);
        assert_eq!(
            parts
                .iter()
                .map(|p| (p.start, p.end, p.speaker.as_deref()))
                .collect::<Vec<_>>(),
            vec![
                (8 * RATE, 8 * RATE + RATE / 4, Some("Speaker 1")),
                (8 * RATE + RATE / 4, 16 * RATE, Some("Speaker 2"))
            ]
        );
    }

    #[test]
    fn property_bounded_speaker_partition_matches_full_timeline() {
        let schedule = Schedule::default();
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
            let bounded = schedule.partition(first, last, 30 * RATE, &turns);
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
                    .find(|r| r.start <= frame && r.end > frame)
                    .unwrap();
                assert_eq!(
                    actual.speaker, expected.speaker,
                    "partition changed at {instant}"
                );
            }
        }
    }

    #[test]
    fn property_committed_prefix_is_immutable_and_draft_and_cache_are_bounded() {
        let mut schedule = Schedule::default();
        let mut seed = 231u64;
        let mut at = 0;
        let mut requests = BTreeSet::new();
        for _ in 0..1200 {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            at += 1 + seed % (RATE / 2);
            let prefix: Vec<_> = schedule
                .committed
                .iter()
                .flat_map(|s| s.segments.clone())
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
                .flat_map(|s| s.segments.clone())
                .collect();
            assert_eq!(&current[..prefix.len()], prefix);
        }
        schedule.advance(at, at, &[], true, decoded).unwrap();
        assert_eq!(schedule.through, at);
        assert!(schedule.draft.is_empty());
        assert!(schedule.cache.is_empty());
    }
}
