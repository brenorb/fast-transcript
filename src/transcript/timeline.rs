//! Authoritative recognition records, independent of presentation and transport.

use anyhow::{bail, Context, Result};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

pub(crate) use crate::meeting_store::Track as SourceId;
use crate::types::{BenchmarkResult, Conversation, TranscriptSegment};

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(transparent)]
pub(crate) struct SpeakerId(u32);

impl SpeakerId {
    pub fn from_label(label: &str) -> Result<Self> {
        // A separate local source is not a remote voice cluster.
        if label == "Microphone" {
            return Ok(Self(u32::MAX));
        }
        let number = label
            .strip_prefix("Speaker ")
            .and_then(|s| s.parse::<u32>().ok());
        match number {
            Some(number) if number > 0 => Ok(Self(number)),
            _ => bail!("invalid session speaker identity"),
        }
    }

    pub fn label(self) -> String {
        if self.0 == u32::MAX {
            return "Microphone".into();
        }
        format!("Speaker {}", self.0)
    }
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum RecordState {
    Draft,
    Committed,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Cue {
    pub start_s: f64,
    pub end_s: f64,
    pub text: String,
}

impl From<TranscriptSegment> for Cue {
    fn from(segment: TranscriptSegment) -> Self {
        Self {
            start_s: segment.start_s,
            end_s: segment.end_s,
            text: segment.text,
        }
    }
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Record {
    pub id: String,
    pub source_id: SourceId,
    pub core_start_frame: u64,
    pub core_end_frame: u64,
    pub input_start_frame: u64,
    pub speaker_id: Option<SpeakerId>,
    pub revision: u64,
    pub state: RecordState,
    pub cues: Vec<Cue>,
}

impl Record {
    pub fn new(source: SourceId, start: u64, end: u64, speaker: Option<SpeakerId>) -> Self {
        Self {
            id: format!("{}:{start}", source.name()),
            source_id: source,
            core_start_frame: start,
            core_end_frame: end,
            input_start_frame: start,
            speaker_id: speaker,
            revision: 1,
            state: RecordState::Draft,
            cues: Vec::new(),
        }
    }

    /// Words and audio bounds seal together. Identity may be revised separately.
    pub fn revise_after(&mut self, previous: &Self) -> Result<()> {
        if self.id != previous.id
            || self.source_id != previous.source_id
            || self.core_start_frame != previous.core_start_frame
        {
            bail!("transcript revision changed its stable identity");
        }
        let words_changed = self.core_end_frame != previous.core_end_frame
            || self.input_start_frame != previous.input_start_frame
            || self.cues != previous.cues;
        if previous.state == RecordState::Committed
            && (words_changed || self.state != RecordState::Committed)
        {
            bail!("transcript revision rewrote committed recognition");
        }
        let changed =
            words_changed || self.speaker_id != previous.speaker_id || self.state != previous.state;
        self.revision = if changed {
            previous
                .revision
                .checked_add(1)
                .context("transcript revision overflow")?
        } else {
            previous.revision
        };
        Ok(())
    }

    pub fn segments(&self) -> Vec<TranscriptSegment> {
        self.cues
            .iter()
            .map(|cue| TranscriptSegment {
                start_s: cue.start_s,
                end_s: cue.end_s,
                text: cue.text.clone(),
                speaker: self.speaker_id.map(SpeakerId::label),
            })
            .collect()
    }
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct SourceFrames {
    pub microphone: u64,
    pub system: u64,
}

impl SourceFrames {
    pub fn new(frames: [u64; 2]) -> Self {
        Self {
            microphone: frames[0],
            system: frames[1],
        }
    }
    fn get(&self, source: SourceId) -> u64 {
        match source {
            SourceId::Microphone => self.microphone,
            SourceId::System => self.system,
        }
    }
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Snapshot {
    pub version: u32,
    pub sample_rate: u32,
    pub revision: u64,
    pub clean_output: bool,
    pub source_frames: SourceFrames,
    pub records: Vec<Record>,
}

impl Snapshot {
    pub fn new(
        revision: u64,
        frames: [u64; 2],
        mut records: Vec<Record>,
        clean_output: bool,
    ) -> Result<Self> {
        records.sort_by_key(|record| (record.core_start_frame, record.source_id.index()));
        let snapshot = Self {
            version: 1,
            sample_rate: crate::SAMPLE_RATE as u32,
            revision,
            clean_output,
            source_frames: SourceFrames::new(frames),
            records,
        };
        snapshot.validate()?;
        Ok(snapshot)
    }

    pub fn validate(&self) -> Result<()> {
        if self.version != 1 || self.sample_rate != crate::SAMPLE_RATE as u32 {
            bail!("unsupported transcript timeline schema or sample rate");
        }
        let mut ids = HashSet::new();
        let mut ends = [0u64; 2];
        for record in &self.records {
            if record.id != format!("{}:{}", record.source_id.name(), record.core_start_frame)
                || !ids.insert(&record.id)
                || record.revision == 0
                || record.revision > self.revision
                || record.core_start_frame >= record.core_end_frame
                || record.input_start_frame > record.core_start_frame
                || record.core_end_frame > self.source_frames.get(record.source_id)
                || record.core_start_frame < ends[record.source_id.index()]
                || record.speaker_id.is_some_and(|id| id.0 == 0)
            {
                bail!("invalid transcript record identity, revision or audio range");
            }
            let start_s = record.input_start_frame as f64 / self.sample_rate as f64;
            let end_s = record.core_end_frame as f64 / self.sample_rate as f64;
            if record.cues.iter().any(|cue| {
                !cue.start_s.is_finite()
                    || !cue.end_s.is_finite()
                    || cue.start_s < start_s
                    || cue.end_s > end_s
                    || cue.end_s <= cue.start_s
                    || cue.text.trim().is_empty()
            }) {
                bail!("invalid transcript cue or audio bounds");
            }
            ends[record.source_id.index()] = record.core_end_frame;
        }
        Ok(())
    }

    pub fn projection(&self) -> Result<Projection> {
        self.validate()?;
        let evidence: Vec<_> = self
            .records
            .iter()
            .flat_map(|r| r.segments().into_iter().map(move |cue| (r.source_id, cue)))
            .collect();
        Ok(project_evidence(&evidence, self.clean_output))
    }
}

/// Shared source-context and echo policy for full and affected-region rendering.
pub(crate) fn project_evidence(
    evidence: &[(SourceId, TranscriptSegment)],
    clean_output: bool,
) -> Projection {
    let mut channels = Vec::new();
    let mut identified = Vec::new();
    for source in SourceId::ALL {
        let mut segments = Vec::new();
        for (_, cue) in evidence.iter().filter(|(s, _)| *s == source) {
            crate::transcript::merge_transcript_segments(&mut segments, vec![cue.clone()]);
        }
        let label = match source {
            SourceId::Microphone => "Microphone",
            SourceId::System => "System",
        };
        for mut segment in segments {
            let identity = segment.speaker.take();
            segment.speaker = Some(label.into());
            identified.push((segment.clone(), identity));
            channels.push(segment);
        }
    }
    let (text, channels) = project_channels(channels, clean_output);
    let mut conversation = crate::output::conversation::from_identified_channels(&identified);
    if clean_output {
        crate::output::conversation::clean(&mut conversation);
    }
    Projection {
        text,
        channels,
        conversation,
    }
}

pub(crate) fn project_channels(
    mut channels: Vec<TranscriptSegment>,
    clean_output: bool,
) -> (String, Vec<TranscriptSegment>) {
    channels.sort_by(|a, b| a.start_s.total_cmp(&b.start_s));
    let mut text = channels
        .iter()
        .map(|s| format!("{}: {}", s.speaker.as_deref().unwrap(), s.text))
        .collect::<Vec<_>>()
        .join("\n");
    if clean_output {
        text = crate::output::clean_pathological_repeated_words(&text);
        for segment in &mut channels {
            segment.text = crate::output::clean_pathological_repeated_words(&segment.text);
        }
    }
    (text, channels)
}

/// Coalesced changes from one published timeline revision to the next.
#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ChangeSet {
    pub version: u32,
    pub base_revision: u64,
    pub revision: u64,
    pub clean_output: bool,
    pub source_frames: SourceFrames,
    pub upsert: Vec<Record>,
    pub remove: Vec<String>,
}

impl ChangeSet {
    /// Reference consumer: validate the complete transition before publication.
    /// A transport may coalesce several internal revisions of the same record.
    #[cfg(test)]
    pub fn apply(&self, snapshot: &mut Snapshot) -> Result<()> {
        if self.version != 1
            || self.base_revision != snapshot.revision
            || self.revision < self.base_revision
            || self.clean_output != snapshot.clean_output
            || SourceId::ALL
                .into_iter()
                .any(|s| self.source_frames.get(s) < snapshot.source_frames.get(s))
        {
            bail!("invalid transcript change version, base revision or source cursor");
        }
        let mut records = snapshot.records.clone();
        let mut seen = HashSet::new();
        for id in &self.remove {
            if !seen.insert(id.as_str()) {
                bail!("duplicate transcript removal");
            }
            let index = records
                .iter()
                .position(|r| &r.id == id)
                .context("transcript removal names an unknown record")?;
            if records[index].state == RecordState::Committed {
                bail!("transcript changes removed committed recognition");
            }
            records.remove(index);
        }
        for incoming in &self.upsert {
            if !seen.insert(incoming.id.as_str()) {
                bail!("duplicate transcript change identity");
            }
            if let Some(previous) = records.iter_mut().find(|r| r.id == incoming.id) {
                let mut checked = incoming.clone();
                checked.revise_after(previous)?;
                if incoming.revision < checked.revision {
                    bail!("transcript change regressed its record revision");
                }
                *previous = incoming.clone();
            } else {
                records.push(incoming.clone());
            }
        }
        if (!self.upsert.is_empty() || !self.remove.is_empty())
            && self.revision == self.base_revision
        {
            bail!("transcript changes did not advance their revision");
        }
        let revised = Snapshot::new(
            self.revision,
            [self.source_frames.microphone, self.source_frames.system],
            records,
            self.clean_output,
        )?;
        *snapshot = revised;
        Ok(())
    }
}

pub(crate) struct Projection {
    pub text: String,
    pub channels: Vec<TranscriptSegment>,
    pub conversation: Conversation,
}

/// All result consumers refresh cached reading fields from one authority.
pub(crate) fn refresh_result(result: &mut BenchmarkResult) -> Result<bool> {
    let Some(timeline) = &result.timeline else {
        return Ok(false);
    };
    let projection = timeline.projection()?;
    let clean = timeline.clean_output;
    result.text = projection.text;
    result.segments = (!projection.channels.is_empty()).then_some(projection.channels);
    result.conversation = Some(projection.conversation);
    if clean {
        for chunk in &mut result.chunks {
            chunk.text = crate::output::clean_pathological_repeated_words(&chunk.text);
        }
    }
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn record(source: SourceId, start: u64, end: u64) -> Record {
        let mut record = Record::new(
            source,
            start,
            end,
            Some(SpeakerId::from_label("Speaker 1").unwrap()),
        );
        record.cues.push(Cue {
            start_s: start as f64 / 16000.,
            end_s: end as f64 / 16000.,
            text: "actual recognized words".into(),
        });
        record
    }

    #[test]
    fn stable_ids_and_revisions_separate_words_identity_and_commitment() {
        let draft = record(SourceId::Microphone, 0, 16000);
        let mut same = draft.clone();
        same.revise_after(&draft).unwrap();
        assert_eq!(same.revision, 1);
        let mut committed = draft.clone();
        committed.state = RecordState::Committed;
        committed.revise_after(&draft).unwrap();
        assert_eq!(committed.id, draft.id);
        assert_eq!(committed.revision, 2);
        let mut relabeled = committed.clone();
        relabeled.speaker_id = Some(SpeakerId::from_label("Speaker 2").unwrap());
        relabeled.revise_after(&committed).unwrap();
        assert_eq!(relabeled.id, committed.id);
        assert_eq!(relabeled.cues, committed.cues);
        assert_eq!(relabeled.revision, 3);
        let mut rewritten = committed.clone();
        rewritten.cues[0].text = "different words".into();
        assert!(rewritten.revise_after(&committed).is_err());
        let mut reopened = committed.clone();
        reopened.state = RecordState::Draft;
        assert!(reopened.revise_after(&committed).is_err());
        let mut another_source = record(SourceId::System, 0, 16000);
        assert_ne!(another_source.id, draft.id);
        assert!(another_source.revise_after(&draft).is_err());
    }

    #[test]
    fn invalid_changes_leave_the_client_snapshot_untouched() {
        let mut item = record(SourceId::Microphone, 0, 16000);
        item.state = RecordState::Committed;
        let original = Snapshot::new(1, [16000, 0], vec![item.clone()], true).unwrap();
        let mut identity = item.clone();
        identity.speaker_id = Some(SpeakerId(2));
        identity.revision = 2;
        let good = ChangeSet {
            version: 1,
            base_revision: 1,
            revision: 2,
            clean_output: true,
            source_frames: original.source_frames.clone(),
            upsert: vec![identity],
            remove: Vec::new(),
        };
        for fault in 0..9 {
            let mut changes = good.clone();
            match fault {
                0 => changes.base_revision = 0,
                1 => changes.version = 99,
                2 => changes.upsert[0].cues[0].text = "rewritten committed words".into(),
                3 => changes.remove.push(item.id.clone()),
                4 => changes.remove.push("microphone:123".into()),
                5 => changes.upsert.push(changes.upsert[0].clone()),
                6 => changes.upsert[0].revision = 1,
                7 => changes.source_frames.microphone = 0,
                _ => changes.clean_output = false,
            }
            let mut client = original.clone();
            assert!(
                changes.apply(&mut client).is_err(),
                "accepted fault {fault}"
            );
            assert_eq!(client, original);
        }
        let mut client = original.clone();
        good.apply(&mut client).unwrap();
        assert_eq!(client.records[0].speaker_id, Some(SpeakerId(2)));
        let accepted = client.clone();
        assert!(
            good.apply(&mut client).is_err(),
            "accepted duplicate/out-of-order update"
        );
        assert_eq!(client, accepted);
    }

    #[test]
    fn snapshot_rejects_ambiguous_identity_duplicate_ids_bad_revisions_and_audio_bounds() {
        let item = record(SourceId::Microphone, 0, 16000);
        let good = Snapshot::new(1, [16000, 0], vec![item.clone()], true).unwrap();
        let encoded = serde_json::to_value(&good).unwrap();
        assert_eq!(encoded["records"][0]["source_id"], "microphone");
        assert_eq!(encoded["records"][0]["speaker_id"], 1);
        assert!(encoded["records"][0]["cues"][0].get("speaker").is_none());
        let mut wrong_kind = encoded.clone();
        wrong_kind["records"][0]["speaker_id"] = serde_json::json!("microphone");
        assert!(serde_json::from_value::<Snapshot>(wrong_kind).is_err());
        assert!(Snapshot::new(1, [16000, 0], vec![item.clone(), item.clone()], true).is_err());
        for change in 0..7 {
            let mut bad = good.clone();
            match change {
                0 => bad.records[0].id = "system:0".into(),
                1 => bad.records[0].revision = 0,
                2 => bad.records[0].revision = 2,
                3 => bad.records[0].core_end_frame += 1,
                4 => bad.records[0].cues[0].start_s = -0.1,
                5 => bad.records[0].speaker_id = Some(SpeakerId(0)),
                _ => bad.version = 99,
            }
            assert!(bad.validate().is_err());
        }
    }

    #[test]
    fn property_records_round_trip_without_source_identity_or_sample_range_loss() {
        let mut seed = 12981u64;
        let mut frames = [0u64; 2];
        let mut records = Vec::new();
        for index in 0..1000 {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            let source = SourceId::ALL[index % 2];
            let start = frames[source.index()];
            let end = start + 1 + seed % 128000;
            let mut item = record(source, start, end);
            item.state = RecordState::Committed;
            frames[source.index()] = end;
            records.push(item);
        }
        let snapshot = Snapshot::new(1, frames, records, false).unwrap();
        let recovered: Snapshot =
            serde_json::from_slice(&serde_json::to_vec(&snapshot).unwrap()).unwrap();
        recovered.validate().unwrap();
        assert_eq!(recovered, snapshot);
    }

    #[test]
    fn projection_matches_legacy_echo_and_cleans_after_duplicate_selection() {
        let mut microphone = record(SourceId::Microphone, 0, 32000);
        let mut system = record(SourceId::System, 0, 32000);
        for item in [&mut microphone, &mut system] {
            item.cues[0].text = "yes yes yes yes yes yes yes yes done.".into();
        }
        let timeline = Snapshot::new(1, [32000, 32000], vec![microphone, system], true).unwrap();
        let projected = timeline.projection().unwrap();
        assert_eq!(projected.channels.len(), 2, "source evidence is retained");
        assert_eq!(
            projected.conversation.segments.len(),
            1,
            "echo selection precedes cleanup"
        );
        assert_eq!(projected.conversation.text, "yes... yes done.");
        assert!(timeline.records[0].cues[0].text.starts_with("yes yes yes"));
        let mut raw = timeline.clone();
        raw.clean_output = false;
        assert_eq!(
            raw.projection().unwrap().conversation.text,
            raw.records[0].cues[0].text
        );
    }
}
