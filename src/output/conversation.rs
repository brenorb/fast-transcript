//! Lossless channel evidence plus a single conservative reading view.

use crate::types::{BenchmarkResult, Conversation, TranscriptSegment};

fn words(text: &str) -> Vec<String> {
    text.split_whitespace()
        .map(|word| {
            word.chars()
                .filter(|c| c.is_alphanumeric())
                .flat_map(char::to_lowercase)
                .collect::<String>()
        })
        .filter(|word| !word.is_empty())
        .collect()
}

enum Echo {
    None,
    Confirmed,
    // Only suppress this fragment when another part of the same long cue
    // independently matches the opposite channel.
    Fragment,
}

// Candidates are ordered by length, so a is the shorter cue.
fn echo(a: &TranscriptSegment, aw: &[String], b: &TranscriptSegment, bw: &[String]) -> Echo {
    if !matches!(
        (a.speaker.as_deref(), b.speaker.as_deref()),
        (Some("Microphone"), Some("System")) | (Some("System"), Some("Microphone"))
    ) || aw.len() < 2
        || aw.len().max(bw.len()) > 512
    {
        return Echo::None;
    }
    let overlap = a.end_s.min(b.end_s) - a.start_s.max(b.start_s);
    let shortest = (a.end_s - a.start_s).min(b.end_s - b.start_s);
    if !shortest.is_finite() || shortest <= 0.0 || overlap < shortest * 0.5 {
        return Echo::None;
    }
    let aligned = (a.start_s - b.start_s).abs() <= 0.25 && (a.end_s - b.end_s).abs() <= 0.40;
    if aw.len() < 4 {
        if aligned && (aw == bw || (bw.len() == 3 && bw.starts_with(aw))) {
            return Echo::Confirmed;
        }
        return if bw.windows(aw.len()).any(|w| w == aw) && overlap >= shortest * 0.9 {
            Echo::Fragment
        } else {
            Echo::None
        };
    }
    let matched = ordered_matches(aw, bw);
    if matched * 10 >= aw.len() * 9 || (aligned && aw.len() >= 8 && matched * 100 >= aw.len() * 85)
    {
        Echo::Confirmed
    } else if aw.len() >= 8 && matched * 4 >= aw.len() * 3 && overlap >= shortest * 0.9 {
        Echo::Fragment
    } else {
        Echo::None
    }
}

fn ordered_matches(aw: &[String], bw: &[String]) -> usize {
    // Ordered word agreement tolerates a few ASR differences without removing
    // a later repetition or a different sentence that shares a few keywords.
    let mut row = vec![0usize; bw.len() + 1];
    for word in aw {
        let mut diagonal = 0;
        for (j, other) in bw.iter().enumerate() {
            let previous = row[j + 1];
            row[j + 1] = if word == other {
                diagonal + 1
            } else {
                row[j + 1].max(row[j])
            };
            diagonal = previous;
        }
    }
    row[bw.len()]
}

// The two recognizers can cut the same utterance at different times. Compare
// the complete local cue with simultaneous direct speech before choosing any
// pairwise winner, so a longer echo cannot erase a remote speaker change.
fn spans_remote_speech(
    index: usize,
    channels: &[TranscriptSegment],
    tokens: &[Vec<String>],
) -> bool {
    let mic = &channels[index];
    let words = &tokens[index];
    if !(4..=512).contains(&words.len()) {
        return false;
    }
    let mut direct = Vec::new();
    let mut count = 0;
    for (i, cue) in channels.iter().enumerate() {
        if cue.speaker.as_deref() == Some("System")
            && mic.end_s.min(cue.end_s) - mic.start_s.max(cue.start_s) > 0.1
        {
            if direct.len() + tokens[i].len() > 512 {
                return false;
            }
            direct.extend_from_slice(&tokens[i]);
            count += 1;
        }
    }
    count >= 2 && ordered_matches(words, &direct) * 100 >= words.len() * 85
}

pub(crate) fn from_channels(channels: &[TranscriptSegment]) -> Conversation {
    reconcile(channels, |_| None)
}

/// Keep capture-source evidence separate from a person's session identity.
pub(crate) fn from_identified_channels(
    channels: &[(TranscriptSegment, Option<String>)],
) -> Conversation {
    let sources: Vec<_> = channels.iter().map(|(cue, _)| cue.clone()).collect();
    reconcile(&sources, |index| channels[index].1.clone())
}

fn reconcile(
    channels: &[TranscriptSegment],
    identity: impl Fn(usize) -> Option<String>,
) -> Conversation {
    let tokens: Vec<_> = channels.iter().map(|s| words(&s.text)).collect();
    let mut candidates: Vec<_> = (0..channels.len())
        .filter(|&i| !tokens[i].is_empty())
        .collect();
    // Preserve the fuller recognition. Equal-length echoes prefer the direct
    // system source over acoustic playback picked up by the microphone.
    candidates.sort_by(|&a, &b| {
        tokens[b]
            .len()
            .cmp(&tokens[a].len())
            .then_with(|| {
                (channels[b].speaker.as_deref() == Some("System"))
                    .cmp(&(channels[a].speaker.as_deref() == Some("System")))
            })
            .then_with(|| channels[a].start_s.total_cmp(&channels[b].start_s))
            .then_with(|| a.cmp(&b))
    });
    let identities: Vec<_> = (0..channels.len()).map(identity).collect();
    let mut displayed = identities.clone();
    let mut suppressed: Vec<_> = identities
        .iter()
        .enumerate()
        .map(|(i, label)| {
            label.as_deref() == Some("Microphone") && spans_remote_speech(i, channels, &tokens)
        })
        .collect();
    let mut retained = Vec::new();
    for (position, &winner) in candidates.iter().enumerate() {
        if suppressed[winner] {
            continue;
        }
        retained.push(winner);
        let mut confirmed = false;
        let mut fragments = Vec::new();
        for &index in &candidates[position + 1..] {
            if suppressed[index]
                || matches!((&identities[index], &identities[winner]),
                (Some(a), Some(b)) if a != b && a != "Microphone" && b != "Microphone")
            {
                continue;
            }
            match echo(
                &channels[index],
                &tokens[index],
                &channels[winner],
                &tokens[winner],
            ) {
                Echo::Confirmed => {
                    // A fuller microphone echo inherits the remote attribution.
                    if identities[winner].as_deref() == Some("Microphone") {
                        if !confirmed {
                            displayed[winner] = identities[index].clone();
                        } else if displayed[winner] != identities[index] {
                            displayed[winner] = None;
                        }
                    }
                    confirmed = true;
                    suppressed[index] = true;
                }
                Echo::Fragment => fragments.push(index),
                Echo::None => {}
            }
        }
        if confirmed {
            for index in fragments {
                suppressed[index] = true;
            }
        }
    }
    retained.sort_by(|&a, &b| {
        channels[a]
            .start_s
            .total_cmp(&channels[b].start_s)
            .then(a.cmp(&b))
    });
    let segments: Vec<_> = retained
        .into_iter()
        .map(|index| {
            let mut segment = channels[index].clone();
            // A capture source is not a person's identity.
            segment.speaker = displayed[index].take();
            segment
        })
        .collect();
    reading_view(segments)
}

fn reading_view(segments: Vec<TranscriptSegment>) -> Conversation {
    let paragraphs = paragraphs(&segments);
    Conversation {
        text: paragraphs
            .iter()
            .map(|s| s.text.as_str())
            .collect::<Vec<_>>()
            .join("\n\n"),
        segments,
        paragraphs,
    }
}

pub(crate) fn clean(view: &mut Conversation) {
    for segment in &mut view.segments {
        segment.text = super::clean_pathological_repeated_words(&segment.text);
    }
    *view = reading_view(std::mem::take(&mut view.segments));
}

/// Group recognition boundaries without inventing words or word-level timings.
pub(crate) fn paragraphs(segments: &[TranscriptSegment]) -> Vec<TranscriptSegment> {
    let mut output = Vec::new();
    append_paragraphs(&mut output, segments);
    output
}

pub(crate) fn append_paragraphs(
    output: &mut Vec<TranscriptSegment>,
    segments: &[TranscriptSegment],
) {
    for segment in segments {
        let words: Vec<_> = segment.text.split_whitespace().collect();
        let mut offset = 0;
        while offset < words.len() {
            let remaining = &words[offset..];
            let limit = remaining.len().min(100);
            let take = if remaining.len() > 100 {
                (50..limit)
                    .rev()
                    .find(|&i| remaining[i].ends_with(['.', '?', '!', '。', '！', '？']))
                    .map_or(limit, |i| i + 1)
            } else {
                limit
            };
            let text = remaining[..take].join(" ");
            let continuation = offset == 0
                && output.last().is_some_and(|last| {
                    last.speaker == segment.speaker
                        && segment.start_s - last.end_s <= 1.8
                        && segment.end_s - last.start_s <= 45.0
                        && last.text.split_whitespace().count() + take <= 100
                        && last.text.chars().count() + text.chars().count() < 700
                });
            if continuation {
                let last = output.last_mut().unwrap();
                last.text.push(' ');
                last.text.push_str(&text);
                last.end_s = last.end_s.max(segment.end_s);
            } else {
                let mut paragraph = segment.clone();
                paragraph.text = text;
                output.push(paragraph);
            }
            offset += take;
        }
    }
}

pub(crate) fn prepare(result: &mut BenchmarkResult) {
    if result.conversation.is_none() && result.transcript_source == "local-meeting-channels" {
        result.conversation = Some(from_channels(
            result.segments.as_deref().unwrap_or_default(),
        ));
    }
    if let Some(view) = &mut result.conversation {
        *view = reading_view(std::mem::take(&mut view.segments));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn segment(start: f64, end: f64, text: &str, source: &str) -> TranscriptSegment {
        TranscriptSegment {
            start_s: start,
            end_s: end,
            text: text.into(),
            speaker: Some(source.into()),
        }
    }

    #[test]
    fn a_split_echo_needs_independent_agreement_and_preserves_unrelated_speech() {
        let system = segment(0., 9., "Please check the next release before the meeting. We need a final answer on this by Friday. Thank you.", "System");
        let first = segment(
            0.,
            4.,
            "Please test the next build before the meeting.",
            "Microphone",
        );
        let last = segment(8., 9., "Thank you.", "Microphone");
        let local = segment(3., 5., "I disagree with that plan.", "Microphone");
        for fragment in [&first, &last] {
            assert_eq!(
                from_channels(&[system.clone(), fragment.clone()])
                    .segments
                    .len(),
                2
            );
        }
        let raw = [
            first,
            local.clone(),
            last,
            system.clone(),
            segment(
                4.,
                8.,
                "We need a final answer on this by Friday.",
                "Microphone",
            ),
        ];
        let view = from_channels(&raw);
        assert_eq!(view.segments.len(), 2);
        assert_eq!(view.segments[0].text, system.text);
        assert_eq!(view.segments[1].text, local.text);
    }

    #[test]
    fn aligned_echoes_require_compatible_speakers_and_timing() {
        for (a, b) in [
            ("Right now", "Right now, please."),
            (
                "Please check the final report before our next meeting",
                "Please check the final report before the next meeting",
            ),
        ] {
            let mic = segment(0.1, 3.1, a, "Microphone");
            let system = segment(0., 3., b, "System");
            assert_eq!(
                from_channels(&[mic.clone(), system.clone()]).segments.len(),
                1
            );
            assert_eq!(
                from_channels(&[segment(1., 4., a, "Microphone"), system.clone()])
                    .segments
                    .len(),
                2
            );
            assert_eq!(
                from_identified_channels(&[
                    (mic, Some("Speaker 1".into())),
                    (system, Some("Speaker 2".into()))
                ])
                .segments
                .len(),
                2
            );
        }
    }

    #[test]
    fn local_echo_across_remote_turns_preserves_both_identities() {
        let channels = [
            (
                segment(
                    0.,
                    6.,
                    "Can we start now? Yes, the team is here.",
                    "Microphone",
                ),
                Some("Microphone".into()),
            ),
            (
                segment(0., 3., "Can we start now?", "System"),
                Some("Speaker 1".into()),
            ),
            (
                segment(3., 6., "Yes, the team is here.", "System"),
                Some("Speaker 2".into()),
            ),
        ];
        let view = from_identified_channels(&channels);
        assert_eq!(view.segments.len(), 2);
        assert_eq!(view.segments[0].speaker.as_deref(), Some("Speaker 1"));
        assert_eq!(view.segments[1].speaker.as_deref(), Some("Speaker 2"));
    }

    #[test]
    fn longer_local_playback_inherits_the_remote_identity() {
        let channels = [
            (
                segment(
                    0.,
                    4.,
                    "Please check the report again tomorrow.",
                    "Microphone",
                ),
                Some("Microphone".into()),
            ),
            (
                segment(0., 4., "Check the report again tomorrow.", "System"),
                Some("Speaker 2".into()),
            ),
            (
                segment(0., 3., "I have a separate question.", "Microphone"),
                Some("Microphone".into()),
            ),
        ];
        let view = from_identified_channels(&channels);
        assert_eq!(view.segments.len(), 2);
        assert_eq!(view.segments[0].speaker.as_deref(), Some("Speaker 2"));
        assert_eq!(view.segments[1].speaker.as_deref(), Some("Microphone"));
    }

    #[test]
    fn screenshot_echo_keeps_the_fuller_sentence_and_raw_evidence() {
        let raw = vec![segment(0., 7., "So this is if you have an idea for something that would be great to have as a simplicity contract.", "Microphone"),
            segment(1., 7., "For something that would be great to have is a simplicity contract.", "System"),
            segment(8., 14., "Whether or not you've implemented it, you can just post your wild ideas there.", "Microphone"),
            segment(8., 14., "Whether or not you've implemented it, you can just post your wild ideas there.", "System")];
        let before = raw.clone();
        let view = from_channels(&raw);
        assert_eq!(raw, before);
        assert_eq!(view.segments.len(), 2);
        assert_eq!(view.segments[0].text, raw[0].text);
        assert!(view.segments.iter().all(|s| s.speaker.is_none()));
    }

    #[test]
    fn channel_reconciliation_preserves_person_identity_and_speaker_paragraphs() {
        let channels = vec![
            (
                segment(
                    0.,
                    4.,
                    "Please send the final proposal tomorrow.",
                    "Microphone",
                ),
                Some("Speaker 1".into()),
            ),
            (
                segment(0., 4., "Please send the final proposal tomorrow.", "System"),
                Some("Speaker 1".into()),
            ),
            (
                segment(4., 6., "I will do that.", "System"),
                Some("Speaker 2".into()),
            ),
        ];
        let view = from_identified_channels(&channels);
        assert_eq!(view.segments.len(), 2);
        assert_eq!(view.paragraphs.len(), 2);
        assert_eq!(view.paragraphs[0].speaker.as_deref(), Some("Speaker 1"));
        assert_eq!(view.paragraphs[1].speaker.as_deref(), Some("Speaker 2"));
        assert_eq!(channels[0].0.speaker.as_deref(), Some("Microphone"));
    }

    #[test]
    fn preserves_short_replies_distinct_speech_and_later_repetitions() {
        let raw = vec![
            segment(0., 2., "Yes", "Microphone"),
            segment(0., 2., "Yes", "System"),
            segment(
                3.,
                6.,
                "Please send the final proposal tomorrow",
                "Microphone",
            ),
            segment(3., 6., "Please send the other proposal today", "System"),
            segment(8., 12., "Please send the final proposal tomorrow", "System"),
        ];
        assert_eq!(from_channels(&raw).segments.len(), raw.len());
    }

    #[test]
    fn paragraphs_join_chunks_and_break_for_pause_speaker_and_duration() {
        let input = vec![
            segment(0., 1., "One sentence.", "S1"),
            segment(1.1, 2., "The next sentence.", "S1"),
            segment(4., 5., "After a pause.", "S1"),
            segment(5., 6., "Another person.", "S2"),
            segment(6., 52., "A long passage.", "S2"),
        ];
        let grouped = paragraphs(&input);
        assert_eq!(grouped.len(), 4);
        assert_eq!(grouped[0].text, "One sentence. The next sentence.");
        assert_eq!((grouped[0].start_s, grouped[0].end_s), (0., 2.));
        assert_eq!(grouped[2].speaker.as_deref(), Some("S2"));
    }

    #[test]
    fn property_paragraphs_preserve_every_word_and_limit_long_text() {
        let mut random = 17u64;
        for index in 0..500 {
            random = random.wrapping_mul(6364136223846793005).wrapping_add(1);
            let count = (random % 430 + 1) as usize;
            let text = (0..count)
                .map(|word| format!("word{index}-{word}é🦀"))
                .collect::<Vec<_>>()
                .join("  ");
            let input = [
                segment(0., 20., &text, "S1"),
                segment(20., 21., "Finish this sentence.", "S1"),
            ];
            let grouped = paragraphs(&input);
            assert!(grouped
                .iter()
                .all(|p| p.text.split_whitespace().count() <= 100));
            let original: Vec<_> = input
                .iter()
                .flat_map(|s| s.text.split_whitespace())
                .collect();
            let actual: Vec<_> = grouped
                .iter()
                .flat_map(|s| s.text.split_whitespace())
                .collect();
            assert_eq!(actual, original);
        }
    }

    #[test]
    fn randomized_channel_swap_and_punctuation_preserve_one_complete_utterance() {
        for index in 0..1000 {
            let start = index as f64 * 0.137;
            let text = format!("Keep every unique word café 東京 number{index}");
            let a = segment(start, start + 4., &text, "System");
            let b = segment(
                start + 0.1,
                start + 4.1,
                &format!("{}!", text.to_uppercase()),
                "Microphone",
            );
            let expected = from_channels(&[a.clone(), b.clone()]);
            assert_eq!(expected, from_channels(&[b, a]));
            assert_eq!(expected.segments.len(), 1);
            assert_eq!(expected.segments[0].text, text);
        }
    }
}
