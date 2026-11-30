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

fn echo(a: &TranscriptSegment, aw: &[String], b: &TranscriptSegment, bw: &[String]) -> bool {
    if !matches!(
        (a.speaker.as_deref(), b.speaker.as_deref()),
        (Some("Microphone"), Some("System")) | (Some("System"), Some("Microphone"))
    ) || aw.len().min(bw.len()) < 4
        || aw.len().max(bw.len()) > 512
    {
        return false;
    }
    let overlap = a.end_s.min(b.end_s) - a.start_s.max(b.start_s);
    let shortest = (a.end_s - a.start_s).min(b.end_s - b.start_s);
    if !shortest.is_finite() || shortest <= 0.0 || overlap < shortest * 0.5 {
        return false;
    }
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
    row[bw.len()] * 100 >= aw.len().min(bw.len()) * 90
}

pub(crate) fn from_channels(channels: &[TranscriptSegment]) -> Conversation {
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
    let mut retained: Vec<usize> = Vec::new();
    for index in candidates {
        if !retained.iter().any(|&other| {
            echo(
                &channels[index],
                &tokens[index],
                &channels[other],
                &tokens[other],
            )
        }) {
            retained.push(index);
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
            segment.speaker = None;
            segment
        })
        .collect();
    Conversation {
        text: segments
            .iter()
            .map(|s| s.text.trim())
            .collect::<Vec<_>>()
            .join("\n"),
        segments,
    }
}

pub(crate) fn prepare(result: &mut BenchmarkResult) {
    if result.conversation.is_none() && result.transcript_source == "local-meeting-channels" {
        result.conversation = Some(from_channels(
            result.segments.as_deref().unwrap_or_default(),
        ));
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
