//! Incremental reading projection. Only time-connected changed evidence is
//! reconciled; untouched components retain their previously rendered segments.

use super::changes::{ReadingChanges, Splice};
use super::timeline::{project_evidence, ChangeSet, Record, SourceId};
use crate::types::{Conversation, TranscriptSegment};
use anyhow::{bail, Result};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

// Nonnegative finite IEEE doubles have the same bit and numeric ordering. Keep
// exact backend cue boundaries: frame rounding would connect unrelated cues.
type Time = u64;
fn time(seconds: f64) -> Time {
    seconds.max(0.).to_bits()
}

#[derive(Clone)]
struct Evidence {
    id: String,
    source: SourceId,
    core: u64,
    cue_index: usize,
    cue: TranscriptSegment,
    start: Time,
    end: Time,
}

struct Component {
    end: Time,
    evidence: Vec<Evidence>,
    reading: Vec<TranscriptSegment>,
    channels: Vec<TranscriptSegment>,
}

#[derive(Clone, PartialEq)]
struct ParagraphStep {
    input: TranscriptSegment,
    emitted: Vec<TranscriptSegment>,
    carry: Option<TranscriptSegment>,
}

#[derive(Default)]
struct Paragraphs {
    steps: Vec<ParagraphStep>,
}

impl Paragraphs {
    fn update(&mut self, splice: &Splice) -> usize {
        self.steps.splice(
            splice.start..splice.start + splice.delete,
            splice.insert.iter().map(|input| ParagraphStep {
                input: input.clone(),
                emitted: Vec::new(),
                carry: None,
            }),
        );
        let mut visited = 0;
        for index in splice.start..self.steps.len() {
            let mut emitted: Vec<_> = index
                .checked_sub(1)
                .and_then(|i| self.steps[i].carry.clone())
                .into_iter()
                .collect();
            crate::output::conversation::append_paragraphs(
                &mut emitted,
                std::slice::from_ref(&self.steps[index].input),
            );
            let carry = emitted.pop();
            visited += 1;
            if index >= splice.start + splice.insert.len()
                && self.steps[index].emitted == emitted
                && self.steps[index].carry == carry
            {
                break;
            }
            self.steps[index].emitted = emitted;
            self.steps[index].carry = carry;
        }
        visited
    }

    fn values(&self) -> Vec<TranscriptSegment> {
        self.steps
            .iter()
            .flat_map(|step| step.emitted.iter())
            .cloned()
            .chain(self.steps.last().and_then(|s| s.carry.clone()))
            .collect()
    }
}

pub(crate) struct LiveView {
    revision: u64,
    clean: bool,
    components: BTreeMap<Time, Component>,
    // This index stores cue starts, not another copy of recognized words.
    records: HashMap<String, Vec<Time>>,
    paragraphs: Paragraphs,
    pub view: Conversation,
    #[cfg(test)]
    visited_evidence: usize,
    #[cfg(test)]
    visited_paragraphs: usize,
}

impl LiveView {
    pub fn new(clean: bool) -> Self {
        Self {
            revision: 0,
            clean,
            components: BTreeMap::new(),
            records: HashMap::new(),
            paragraphs: Paragraphs::default(),
            view: Conversation {
                text: String::new(),
                segments: Vec::new(),
                paragraphs: Vec::new(),
            },
            #[cfg(test)]
            visited_evidence: 0,
            #[cfg(test)]
            visited_paragraphs: 0,
        }
    }

    pub fn update(&mut self, changes: &ChangeSet) -> Result<ReadingChanges> {
        if changes.version != 1
            || changes.base_revision != self.revision
            || changes.revision < self.revision
            || changes.clean_output != self.clean
        {
            bail!("invalid incremental reading revision");
        }
        let changed: HashSet<_> = changes
            .remove
            .iter()
            .map(String::as_str)
            .chain(changes.upsert.iter().map(|r| r.id.as_str()))
            .collect();
        for record in &changes.upsert {
            // Validate changed evidence in isolation; no full-history scan.
            super::timeline::Snapshot::new(
                changes.revision,
                [
                    changes.source_frames.microphone,
                    changes.source_frames.system,
                ],
                vec![record.clone()],
                self.clean,
            )?;
        }
        let mut keys = BTreeSet::new();
        for id in &changed {
            if let Some(starts) = self.records.remove(*id) {
                for start in starts {
                    if let Some((&key, _)) = self.components.range(..=start).next_back() {
                        keys.insert(key);
                    }
                }
            }
        }
        let mut pending: BTreeMap<Time, Vec<Evidence>> = BTreeMap::new();
        for key in keys {
            if let Some(component) = self.components.remove(&key) {
                for cue in component
                    .evidence
                    .into_iter()
                    .filter(|e| !changed.contains(e.id.as_str()))
                {
                    pending.entry(cue.start).or_default().push(cue);
                }
            }
        }
        for record in &changes.upsert {
            self.insert_record(record, &mut pending);
        }
        #[cfg(test)]
        {
            self.visited_evidence = 0;
        }
        while let Some((mut start, mut evidence)) = pending.pop_first() {
            let mut end = evidence.iter().map(|e| e.end).max().unwrap();
            loop {
                // A grown/revised cue can bridge a preceding component.
                if let Some((&key, component)) = self.components.range(..=start).next_back() {
                    if component.end > start {
                        let component = self.components.remove(&key).unwrap();
                        start = key;
                        end = end.max(component.end);
                        evidence.extend(component.evidence);
                        continue;
                    }
                }
                if let Some((&key, _)) = self.components.range(start..end).next() {
                    let component = self.components.remove(&key).unwrap();
                    end = end.max(component.end);
                    evidence.extend(component.evidence);
                    continue;
                }
                if pending.first_key_value().is_some_and(|(&key, _)| key < end) {
                    let (_, more) = pending.pop_first().unwrap();
                    end = end.max(more.iter().map(|e| e.end).max().unwrap());
                    evidence.extend(more);
                    continue;
                }
                break;
            }
            evidence.sort_by_key(|e| (e.core, e.source.index(), e.cue_index));
            #[cfg(test)]
            {
                self.visited_evidence += evidence.len();
            }
            let input: Vec<_> = evidence.iter().map(|e| (e.source, e.cue.clone())).collect();
            let mut projection = project_evidence(&input, false);
            if self.clean {
                crate::output::conversation::clean(&mut projection.conversation);
            }
            let reading = projection.conversation.segments;
            let channels = projection.channels;
            self.components.insert(
                start,
                Component {
                    end,
                    evidence,
                    reading,
                    channels,
                },
            );
        }
        let segments: Vec<_> = self
            .components
            .values()
            .flat_map(|c| c.reading.iter().cloned())
            .collect();
        let segment_changes = Splice::between(&self.view.segments, &segments);
        let visited = self.paragraphs.update(&segment_changes);
        #[cfg(test)]
        {
            self.visited_paragraphs = visited;
        }
        #[cfg(not(test))]
        let _ = visited;
        let paragraphs = self.paragraphs.values();
        let paragraph_changes = Splice::between(&self.view.paragraphs, &paragraphs);
        let text = paragraphs
            .iter()
            .map(|p| p.text.as_str())
            .collect::<Vec<_>>()
            .join("\n\n");
        self.view = Conversation {
            text,
            segments,
            paragraphs,
        };
        let result = ReadingChanges {
            version: 1,
            base_revision: self.revision,
            revision: changes.revision,
            segments: segment_changes,
            paragraphs: paragraph_changes,
        };
        self.revision = changes.revision;
        Ok(result)
    }

    pub fn projection(&self) -> super::timeline::Projection {
        let channels = self
            .components
            .values()
            .flat_map(|c| c.channels.iter().cloned())
            .collect();
        let (text, channels) = super::timeline::project_channels(channels, self.clean);
        super::timeline::Projection {
            text,
            channels,
            conversation: self.view.clone(),
        }
    }

    fn insert_record(&mut self, record: &Record, pending: &mut BTreeMap<Time, Vec<Evidence>>) {
        let cues = record.segments();
        self.records.insert(
            record.id.clone(),
            cues.iter().map(|s| time(s.start_s)).collect(),
        );
        // An out-of-order backend cue can interrupt an otherwise overlapping
        // pair in the source merger. Keep that record's complete ordering
        // dependency together rather than silently reordering its evidence.
        let unordered = cues.windows(2).any(|p| p[0].start_s > p[1].start_s);
        let first = cues.iter().map(|s| time(s.start_s)).min().unwrap_or(0);
        let anchor = time(record.core_start_frame as f64 / crate::SAMPLE_RATE as f64);
        let last = cues
            .iter()
            .map(|s| time(s.end_s))
            .max()
            .unwrap_or(0)
            .max(anchor);
        for (cue_index, cue) in cues.into_iter().enumerate() {
            let start = if unordered { first } else { time(cue.start_s) };
            // A context-only cue still interrupts the source's processing
            // order. Extend its dependency to the core anchor so a following
            // cue cannot merge across this intervening evidence.
            let end = if unordered {
                last
            } else {
                time(cue.end_s).max(anchor)
            };
            pending.entry(start).or_default().push(Evidence {
                id: record.id.clone(),
                source: record.source_id,
                core: record.core_start_frame,
                cue_index,
                cue,
                start,
                end,
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::transcript::timeline::{Cue, Snapshot, SourceFrames, SpeakerId};

    fn record(source: SourceId, first: u64, text: String) -> Record {
        let mut item = Record::new(source, first, first + 8 * 16000, None);
        item.input_start_frame = first.saturating_sub(8000);
        item.cues = vec![Cue {
            start_s: first as f64 / 16000. + 1.,
            end_s: first as f64 / 16000. + 2.,
            text,
        }];
        item
    }

    #[test]
    fn random_local_changes_match_full_projection_including_echoes_repartitioning_and_cue_order() {
        for clean in [false, true] {
            let mut cache = LiveView::new(clean);
            let mut records: BTreeMap<String, Record> = BTreeMap::new();
            let mut frames = [0; 2];
            let mut seed = 731u64;
            for revision in 1..=1500 {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
                let source = SourceId::ALL[(seed % 2) as usize];
                let mut remove = Vec::new();
                let mut upsert = Vec::new();
                if revision % 5 == 0 && records.len() > 2 {
                    let id = records
                        .keys()
                        .nth(seed as usize % records.len())
                        .unwrap()
                        .clone();
                    if revision % 10 == 0 {
                        records.remove(&id);
                        remove.push(id);
                    } else {
                        let mut item = records[&id].clone();
                        item.speaker_id = Some(
                            SpeakerId::from_label(&format!("Speaker {}", seed % 3 + 1)).unwrap(),
                        );
                        item.revision += 1;
                        if revision % 15 == 0 {
                            item.cues.reverse();
                        }
                        records.insert(id, item.clone());
                        upsert.push(item);
                    }
                } else {
                    let first = frames[source.index()];
                    let text = match seed % 4 {
                        0 => "the same complete words are heard twice".into(),
                        1 => "yes yes yes yes yes yes done é 漢 ✍️".into(),
                        2 => (0..150)
                            .map(|n| format!("word{n}"))
                            .collect::<Vec<_>>()
                            .join(" "),
                        _ => format!("Independent sentence {revision}."),
                    };
                    let mut item = record(source, first, text);
                    // Include real left-context dependencies and overlapping
                    // copies on the other source, not only isolated examples.
                    if seed % 3 == 0 {
                        item.cues[0].start_s = item.input_start_frame as f64 / 16000.;
                        item.cues[0].end_s = item.core_end_frame as f64 / 16000.;
                    }
                    if seed % 7 == 0 {
                        item.cues.push(Cue {
                            start_s: first as f64 / 16000. + 4.,
                            end_s: first as f64 / 16000. + 5.,
                            text: "later independent evidence".into(),
                        });
                        item.cues.push(Cue {
                            start_s: first as f64 / 16000. + 1.5,
                            end_s: first as f64 / 16000. + 3.,
                            text: item.cues[0].text.clone(),
                        });
                    }
                    frames[source.index()] = item.core_end_frame;
                    // Keep the full-reference oracle small; the separate
                    // eight-hour check covers historical scaling directly.
                    if records.len() >= 40 {
                        let id = records.keys().next().unwrap().clone();
                        records.remove(&id);
                        remove.push(id);
                    }
                    records.insert(item.id.clone(), item.clone());
                    upsert.push(item);
                }
                let changes = ChangeSet {
                    version: 1,
                    base_revision: revision - 1,
                    revision,
                    clean_output: clean,
                    source_frames: SourceFrames::new(frames),
                    upsert,
                    remove,
                };
                cache.update(&changes).unwrap();
                let expected =
                    Snapshot::new(revision, frames, records.values().cloned().collect(), clean)
                        .unwrap()
                        .projection()
                        .unwrap();
                let materialized = cache.projection();
                assert_eq!(materialized.text, expected.text);
                assert_eq!(materialized.channels, expected.channels);
                assert_eq!(
                    cache.view, expected.conversation,
                    "clean={clean}, revision={revision}"
                );
            }
        }
    }

    #[test]
    fn context_only_cues_preserve_source_order_between_overlapping_neighbors() {
        let mut items = Vec::new();
        for (first, end, cue_start, cue_end, text) in [
            (0, 128000, 7.9, 8., "the same full sentence"),
            (128000, 129600, 7.5, 7.8, "intervening context words"),
            (129600, 131200, 7.9, 8.1, "the same full sentence"),
        ] {
            let mut item = Record::new(SourceId::Microphone, first, end, None);
            item.input_start_frame = first.saturating_sub(8000);
            item.cues = vec![Cue {
                start_s: cue_start,
                end_s: cue_end,
                text: text.into(),
            }];
            items.push(item);
        }
        let mut view = LiveView::new(false);
        view.update(&ChangeSet {
            version: 1,
            base_revision: 0,
            revision: 1,
            clean_output: false,
            source_frames: SourceFrames::new([131200, 0]),
            upsert: items.clone(),
            remove: Vec::new(),
        })
        .unwrap();
        let expected = Snapshot::new(1, [131200, 0], items, false)
            .unwrap()
            .projection()
            .unwrap();
        assert_eq!(view.view, expected.conversation);
        assert_eq!(view.view.segments.len(), 3);
    }

    #[test]
    fn a_local_identity_update_reuses_unrelated_hours_of_reading_evidence() {
        let mut cache = LiveView::new(true);
        let mut records = Vec::new();
        for index in 0..3600 {
            records.push(record(
                SourceId::Microphone,
                index * 8 * 16000,
                format!("Meeting sentence {index}."),
            ));
        }
        let mut changes = ChangeSet {
            version: 1,
            base_revision: 0,
            revision: 1,
            clean_output: true,
            source_frames: SourceFrames::new([8 * 3600 * 16000, 0]),
            upsert: records.clone(),
            remove: Vec::new(),
        };
        cache.update(&changes).unwrap();
        changes.base_revision = 1;
        changes.revision = 2;
        let mut changed = records[1800].clone();
        changed.speaker_id = Some(SpeakerId::from_label("Speaker 2").unwrap());
        changed.revision = 2;
        changes.upsert = vec![changed];
        let patch = cache.update(&changes).unwrap();
        assert_eq!(cache.visited_evidence, 1);
        assert!(
            cache.visited_paragraphs <= 12,
            "visited {} paragraph steps",
            cache.visited_paragraphs
        );
        assert_eq!(patch.segments.delete, 1);
        assert_eq!(patch.segments.insert.len(), 1);
        assert_eq!(cache.components.len(), 3600);
    }
}
