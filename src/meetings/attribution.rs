//! Speaker changes split audio, never words estimated from a coarse ASR cue.

use anyhow::Result;
use serde::Deserialize;
use std::collections::BTreeSet;

use crate::types::TranscriptSegment;

#[derive(Clone, Debug, Deserialize, PartialEq)]
pub(super) struct Turn {
    pub start_s: f64,
    pub end_s: f64,
    pub speaker: String,
}

#[derive(Clone, Debug, PartialEq)]
pub(super) struct Region {
    pub start_s: f64,
    pub end_s: f64,
    pub speaker: Option<String>,
}

/// Partition the complete cue, retaining uncertain gaps and overlapping voices.
pub(super) fn regions(cue: &TranscriptSegment, turns: &[Turn]) -> Vec<Region> {
    let relevant: Vec<_> = turns
        .iter()
        .filter(|t| t.end_s > cue.start_s && t.start_s < cue.end_s)
        .collect();
    let mut cuts = vec![cue.start_s, cue.end_s];
    for turn in &relevant {
        cuts.extend([turn.start_s.max(cue.start_s), turn.end_s.min(cue.end_s)]);
    }
    cuts.sort_by(f64::total_cmp);
    cuts.dedup();
    let mut pieces: Vec<_> = cuts
        .windows(2)
        .map(|bounds| {
            let active: BTreeSet<_> = relevant
                .iter()
                .filter(|t| t.start_s < bounds[1] && t.end_s > bounds[0])
                .map(|t| t.speaker.clone())
                .collect();
            (
                Region {
                    start_s: bounds[0],
                    end_s: bounds[1],
                    speaker: (active.len() == 1).then(|| active.first().unwrap().clone()),
                },
                !active.is_empty(),
            )
        })
        .collect();
    // Short silent gaps may connect the same person. Between different people,
    // split silence at its midpoint. Never fill a region with overlapping voices.
    for i in 0..pieces.len() {
        if pieces[i].1 || pieces[i].0.end_s - pieces[i].0.start_s > 1.8 {
            continue;
        }
        let left = i.checked_sub(1).and_then(|j| pieces[j].0.speaker.clone());
        let right = pieces.get(i + 1).and_then(|p| p.0.speaker.clone());
        if left == right || left.is_none() || right.is_none() {
            pieces[i].0.speaker = left.or(right);
        }
    }
    let mut output: Vec<Region> = Vec::new();
    for (i, (piece, active)) in pieces.iter().enumerate() {
        let mut incoming = vec![piece.clone()];
        if !active && piece.speaker.is_none() && piece.end_s - piece.start_s <= 1.8 {
            let left = i.checked_sub(1).and_then(|j| pieces[j].0.speaker.clone());
            let right = pieces.get(i + 1).and_then(|p| p.0.speaker.clone());
            if left.is_some() && right.is_some() && left != right {
                let middle = (piece.start_s + piece.end_s) / 2.;
                incoming = vec![
                    Region {
                        start_s: piece.start_s,
                        end_s: middle,
                        speaker: left,
                    },
                    Region {
                        start_s: middle,
                        end_s: piece.end_s,
                        speaker: right,
                    },
                ];
            }
        }
        for piece in incoming {
            if let Some(last) = output.last_mut().filter(|p| p.speaker == piece.speaker) {
                last.end_s = piece.end_s;
            } else {
                output.push(piece);
            }
        }
    }
    output
}

/// Keep original text when there is only one voice. If a cue spans different
/// voices, recognize each actual audio region using the caller's loaded engine.
pub(super) fn attribute(
    cue: &TranscriptSegment,
    regions: &[Region],
    mut recognize: impl FnMut(&Region) -> Result<Vec<TranscriptSegment>>,
) -> Result<Vec<TranscriptSegment>> {
    if regions.len() <= 1 && !cue.text.is_empty() {
        let mut segment = cue.clone();
        segment.speaker = regions.first().and_then(|r| r.speaker.clone());
        return Ok(vec![segment]);
    }
    let mut result = Vec::new();
    for region in regions {
        for mut segment in recognize(region)? {
            segment.start_s = segment.start_s.max(region.start_s);
            segment.end_s = segment.end_s.min(region.end_s);
            segment.speaker.clone_from(&region.speaker);
            if segment.end_s > segment.start_s && !segment.text.trim().is_empty() {
                result.push(segment);
            }
        }
    }
    if result.is_empty() {
        let mut original = cue.clone();
        original.speaker = None;
        result.push(original);
    }
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cue(end_s: f64) -> TranscriptSegment {
        TranscriptSegment {
            start_s: 0.,
            end_s,
            text: "Original complete evidence".into(),
            speaker: None,
        }
    }
    fn turn(start_s: f64, end_s: f64, speaker: &str) -> Turn {
        Turn {
            start_s,
            end_s,
            speaker: speaker.into(),
        }
    }

    #[test]
    fn a_thirty_second_coarse_cue_is_recognized_from_separate_audio_regions() {
        let original = cue(30.);
        let parts = regions(
            &original,
            &[turn(0., 14., "Speaker 1"), turn(15., 30., "Speaker 2")],
        );
        let mut reads = Vec::new();
        let attributed = attribute(&original, &parts, |r| {
            reads.push((r.start_s, r.end_s));
            let mut decoded = cue(r.end_s);
            decoded.start_s = r.start_s;
            decoded.text = if r.start_s == 0. {
                "First person's words"
            } else {
                "Second person's reply"
            }
            .into();
            Ok(vec![decoded])
        })
        .unwrap();
        assert_eq!(reads, vec![(0., 14.5), (14.5, 30.)]);
        assert_eq!(
            attributed
                .iter()
                .map(|s| s.speaker.as_deref())
                .collect::<Vec<_>>(),
            vec![Some("Speaker 1"), Some("Speaker 2")]
        );
        assert_eq!(original.text, "Original complete evidence");
    }

    #[test]
    fn overlap_is_unknown_and_empty_redecoding_preserves_the_original_words() {
        let original = cue(6.);
        let parts = regions(&original, &[turn(0., 4., "A"), turn(2., 6., "B")]);
        assert_eq!(parts[1].speaker, None);
        assert_eq!((parts[1].start_s, parts[1].end_s), (2., 4.));
        assert_eq!(
            attribute(&original, &parts, |_| Ok(vec![])).unwrap(),
            vec![original]
        );
    }

    #[test]
    fn property_partitions_cover_every_sample_once_and_never_label_overlapping_voices() {
        let mut seed = 98231u64;
        for _ in 0..1000 {
            let mut next = || {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
                seed
            };
            let turns: Vec<_> = (0..10)
                .map(|i| {
                    let start = (next() % 290) as f64 / 10.;
                    turn(
                        start,
                        (start + (next() % 20 + 1) as f64 / 10.).min(30.),
                        if i % 2 == 0 { "A" } else { "B" },
                    )
                })
                .collect();
            let partition = regions(&cue(30.), &turns);
            assert_eq!(partition.first().unwrap().start_s, 0.);
            assert_eq!(partition.last().unwrap().end_s, 30.);
            for pair in partition.windows(2) {
                assert_eq!(pair[0].end_s, pair[1].start_s);
            }
            for region in &partition {
                assert!(region.end_s > region.start_s);
                for t in 0..300 {
                    let instant = (t as f64 + 0.5) / 10.;
                    if instant < region.start_s || instant >= region.end_s {
                        continue;
                    }
                    let active: BTreeSet<_> = turns
                        .iter()
                        .filter(|s| s.start_s <= instant && instant < s.end_s)
                        .map(|s| &s.speaker)
                        .collect();
                    if active.len() > 1 {
                        assert!(region.speaker.is_none());
                    }
                }
            }
        }
    }
}
