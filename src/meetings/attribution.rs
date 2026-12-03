//! Speaker changes split audio, never words estimated from a coarse ASR cue.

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
    fn speaker_gap_partitions_actual_audio_at_its_midpoint() {
        let parts = regions(
            &cue(30.),
            &[turn(0., 14., "Speaker 1"), turn(15., 30., "Speaker 2")],
        );
        assert_eq!(
            parts
                .iter()
                .map(|r| (r.start_s, r.end_s))
                .collect::<Vec<_>>(),
            vec![(0., 14.5), (14.5, 30.)]
        );
        assert_eq!(
            parts
                .iter()
                .map(|r| r.speaker.as_deref())
                .collect::<Vec<_>>(),
            vec![Some("Speaker 1"), Some("Speaker 2")]
        );
    }

    #[test]
    fn overlapping_voices_remain_unattributed() {
        let parts = regions(&cue(6.), &[turn(0., 4., "A"), turn(2., 6., "B")]);
        assert_eq!(parts[1].speaker, None);
        assert_eq!((parts[1].start_s, parts[1].end_s), (2., 4.));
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
