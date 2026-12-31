//! Pure rendering and cleanup of transcript results across output formats.

pub(crate) mod conversation;

use anyhow::{bail, Result};

use crate::types::{
    BenchmarkChunk, BenchmarkResult, OutputFormat, SpeakersFormat, SubtitleFormat, TextFormat,
    TranscriptSegment,
};

pub(crate) fn normalize_speaker_label(label: &str, unknown_label: &str) -> String {
    let cleaned = label.trim();
    if cleaned.is_empty() {
        return unknown_label.to_string();
    }

    let formatted = cleaned
        .strip_prefix("SPEAKER_")
        .or_else(|| cleaned.strip_prefix("S"));
    if let Some(suffix) = formatted {
        if !suffix.is_empty() && suffix.chars().all(|ch| ch.is_ascii_digit()) {
            if let Ok(number) = suffix.parse::<usize>() {
                return format!("SPEAKER_{number:02}");
            }
        }
    }

    cleaned.to_string()
}

pub(crate) fn format_hhmmss(seconds: f64) -> String {
    let total_seconds = if seconds.is_finite() {
        seconds.max(0.0).floor() as u64
    } else {
        0
    };
    let hours = total_seconds / 3600;
    let minutes = (total_seconds % 3600) / 60;
    let seconds = total_seconds % 60;
    format!("{hours:02}:{minutes:02}:{seconds:02}")
}

pub(crate) fn format_subtitle_timestamp(seconds: f64, millis_separator: char) -> String {
    let total_millis = if seconds.is_finite() {
        (seconds.max(0.0) * 1000.0).round() as u64
    } else {
        0
    };
    let hours = total_millis / 3_600_000;
    let minutes = (total_millis % 3_600_000) / 60_000;
    let seconds = (total_millis % 60_000) / 1_000;
    let millis = total_millis % 1_000;
    format!("{hours:02}:{minutes:02}:{seconds:02}{millis_separator}{millis:03}")
}

pub(crate) fn collapse_whitespace(value: &str) -> String {
    value.split_whitespace().collect::<Vec<_>>().join(" ")
}

const CLEAN_REPEAT_ALLOWLIST: &[&str] = &[
    "a", "ah", "and", "de", "e", "eh", "eu", "i", "o", "the", "to", "uh", "um", "we",
];

const CLEAN_REPEAT_FILLERS: &[&str] = &["ah", "eh", "uh", "um"];

fn split_token_affixes(token: &str) -> (&str, &str, &str) {
    let start = token
        .char_indices()
        .find(|(_, ch)| ch.is_alphanumeric() || *ch == '\'')
        .map(|(index, _)| index)
        .unwrap_or(token.len());
    let end = token
        .char_indices()
        .rev()
        .find(|(_, ch)| ch.is_alphanumeric() || *ch == '\'')
        .map(|(index, ch)| index + ch.len_utf8())
        .unwrap_or(start);
    (&token[..start], &token[start..end], &token[end..])
}

pub(crate) fn repeated_word_threshold(normalized: &str) -> Option<usize> {
    if normalized.is_empty() {
        return None;
    }

    if CLEAN_REPEAT_FILLERS.contains(&normalized) || CLEAN_REPEAT_ALLOWLIST.contains(&normalized) {
        return Some(4);
    }

    let char_count = normalized.chars().count();
    if char_count <= 3 {
        return Some(5);
    }

    None
}

pub(crate) fn clean_pathological_repeated_words(text: &str) -> String {
    let tokens = text.split_whitespace().collect::<Vec<_>>();
    if tokens.is_empty() {
        return String::new();
    }

    let mut output = Vec::with_capacity(tokens.len());
    let mut index = 0usize;

    while index < tokens.len() {
        let (_, first_core, _) = split_token_affixes(tokens[index]);
        let normalized = first_core.to_lowercase();
        if normalized.is_empty() {
            output.push(tokens[index].to_string());
            index += 1;
            continue;
        }

        let mut run_end = index + 1;
        while run_end < tokens.len() {
            let (_, candidate_core, _) = split_token_affixes(tokens[run_end]);
            if candidate_core.to_lowercase() != normalized {
                break;
            }
            run_end += 1;
        }

        let run_len = run_end - index;
        let threshold = repeated_word_threshold(&normalized);
        if threshold.is_some_and(|value| run_len >= value) {
            let (first_leading, first_core, _) = split_token_affixes(tokens[index]);
            let (_, last_core, last_trailing) = split_token_affixes(tokens[run_end - 1]);
            output.push(format!("{first_leading}{first_core}..."));
            output.push(format!("{last_core}{last_trailing}"));
        } else {
            output.extend(
                tokens[index..run_end]
                    .iter()
                    .map(|token| (*token).to_string()),
            );
        }

        index = run_end;
    }

    collapse_whitespace(&output.join(" "))
}

fn cleaned_transcript_segment(segment: &TranscriptSegment) -> TranscriptSegment {
    let mut cleaned = segment.clone();
    cleaned.text = clean_pathological_repeated_words(&cleaned.text);
    cleaned
}

fn cleaned_benchmark_chunk(chunk: &BenchmarkChunk) -> BenchmarkChunk {
    let mut cleaned = chunk.clone();
    cleaned.text = clean_pathological_repeated_words(&cleaned.text);
    cleaned
}

pub(crate) fn cleaned_benchmark_result(result: &BenchmarkResult) -> BenchmarkResult {
    let mut cleaned = result.clone();
    cleaned.text = clean_pathological_repeated_words(&cleaned.text);
    cleaned.chunks = cleaned
        .chunks
        .iter()
        .map(cleaned_benchmark_chunk)
        .collect::<Vec<_>>();
    cleaned.segments = cleaned.segments.as_ref().map(|segments| {
        segments
            .iter()
            .map(cleaned_transcript_segment)
            .collect::<Vec<_>>()
    });
    clean_conversation(&mut cleaned);
    cleaned
}

pub(crate) fn clean_conversation(result: &mut BenchmarkResult) {
    if result.conversation.is_none() {
        conversation::prepare(result);
    }
    if let Some(view) = &mut result.conversation {
        conversation::clean(view);
    }
}

fn segment_display_text(segment: &TranscriptSegment, include_speaker: bool) -> String {
    let text = segment.text.trim();
    if !include_speaker {
        return text.to_string();
    }

    match segment
        .speaker
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty())
    {
        Some(speaker) => format!("{}: {text}", normalize_speaker_label(speaker, "UNKNOWN")),
        None => text.to_string(),
    }
}

fn render_plain_text(result: &BenchmarkResult) -> String {
    if let Some(segments) = result.segments.as_deref() {
        return segments
            .iter()
            .map(|segment| segment.text.trim())
            .filter(|text| !text.is_empty())
            .collect::<Vec<_>>()
            .join("\n");
    }

    result.text.trim().to_string()
}

fn render_compact_text(result: &BenchmarkResult) -> String {
    result.text.trim().replace("\n", " ").trim().to_string()
}

fn normalized_speaker_label(speaker: Option<&str>) -> Option<String> {
    speaker
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(|value| normalize_speaker_label(value, "UNKNOWN"))
}

pub(crate) fn render_speaker_lines(
    segments: &[TranscriptSegment],
    speakers_format: SpeakersFormat,
    merge_consecutive: bool,
) -> Vec<String> {
    let mut lines = Vec::new();
    let mut current_speaker: Option<String> = None;
    let mut current_start_s = 0.0;
    let mut current_parts: Vec<&str> = Vec::new();

    let flush = |lines: &mut Vec<String>,
                 current_speaker: &mut Option<String>,
                 current_start_s: &mut f64,
                 current_parts: &mut Vec<&str>| {
        let text = current_parts.join(" ").trim().to_string();
        current_parts.clear();
        if text.is_empty() {
            current_speaker.take();
            return;
        }
        let speaker_prefix = current_speaker
            .take()
            .map(|speaker| format!("{speaker}: "))
            .unwrap_or_default();
        let line = match speakers_format {
            SpeakersFormat::Plain => format!("{speaker_prefix}{text}"),
            SpeakersFormat::Timestamped => {
                format!(
                    "{} - {speaker_prefix}{text}",
                    format_hhmmss(*current_start_s)
                )
            }
        };
        lines.push(line);
    };

    for segment in segments {
        let text = segment.text.trim();
        if text.is_empty() {
            continue;
        }

        let speaker = normalized_speaker_label(segment.speaker.as_deref());
        if merge_consecutive && !current_parts.is_empty() && current_speaker == speaker {
            current_parts.push(text);
            continue;
        }

        flush(
            &mut lines,
            &mut current_speaker,
            &mut current_start_s,
            &mut current_parts,
        );
        current_start_s = segment.start_s;
        current_speaker = speaker;
        current_parts.push(text);
    }

    flush(
        &mut lines,
        &mut current_speaker,
        &mut current_start_s,
        &mut current_parts,
    );
    lines
}

fn render_timestamped_text_lines(segments: &[TranscriptSegment]) -> Vec<String> {
    segments
        .iter()
        .filter_map(|segment| {
            let text = segment.text.trim();
            if text.is_empty() {
                None
            } else {
                Some(format!("{} - {text}", format_hhmmss(segment.start_s)))
            }
        })
        .collect()
}

/// Longest subtitle line, in characters, before the cue text wraps.
const SUBTITLE_LINE_CHARS: usize = 42;
/// Longest cue, in characters: two full lines.
const SUBTITLE_CUE_CHARS: usize = 2 * SUBTITLE_LINE_CHARS;
/// Longest time one cue stays on screen before it is split.
const SUBTITLE_CUE_SECONDS: f64 = 7.0;

struct SubtitleCue {
    start_s: f64,
    end_s: f64,
    text: String,
}

/// Turns transcript segments into readable subtitle cues.
///
/// Recognition segments can be whole sentences lasting tens of seconds. A segment
/// longer than two lines or `SUBTITLE_CUE_SECONDS` is split at word boundaries,
/// preferring punctuation, and its time span is shared out in proportion to the
/// characters of each piece. Every cue is then wrapped into at most two balanced
/// lines when its words allow it.
fn subtitle_cues(segments: &[TranscriptSegment]) -> Vec<SubtitleCue> {
    let mut cues = Vec::new();
    for segment in segments
        .iter()
        .filter(|segment| segment.end_s > segment.start_s && !segment.text.trim().is_empty())
    {
        let body = segment.text.trim();
        let display = segment_display_text(segment, true);
        let label = display.strip_suffix(body).unwrap_or_default();
        let max_chars = SUBTITLE_CUE_CHARS
            .saturating_sub(label.chars().count())
            .max(SUBTITLE_LINE_CHARS);
        let duration = segment.end_s - segment.start_s;
        let word_count = body.split_whitespace().count();
        let mut pieces = body
            .chars()
            .count()
            .div_ceil(max_chars)
            .max((duration / SUBTITLE_CUE_SECONDS).ceil() as usize)
            .clamp(1, word_count.max(1));
        let timed = loop {
            let timed = time_subtitle_chunks(
                split_subtitle_words(body, pieces, max_chars),
                segment.start_s,
                segment.end_s,
            );
            let fits = timed
                .iter()
                .all(|(start_s, end_s, _)| end_s - start_s <= SUBTITLE_CUE_SECONDS + 1e-9);
            if fits || pieces >= word_count {
                break timed;
            }
            pieces += 1;
        };
        cues.extend(
            timed
                .into_iter()
                .map(|(start_s, end_s, chunk)| SubtitleCue {
                    start_s,
                    end_s,
                    text: wrap_subtitle_lines(&format!("{label}{chunk}")),
                }),
        );
    }
    cues
}

/// Shares a segment's time span among its chunks in proportion to their characters.
fn time_subtitle_chunks(chunks: Vec<String>, start_s: f64, end_s: f64) -> Vec<(f64, f64, String)> {
    let weights: Vec<usize> = chunks
        .iter()
        .map(|chunk| chunk.chars().count() + 1)
        .collect();
    let total_weight: usize = weights.iter().sum();
    let last = chunks.len().saturating_sub(1);
    let mut cue_start = start_s;
    let mut elapsed_weight = 0;
    chunks
        .into_iter()
        .enumerate()
        .map(|(index, chunk)| {
            elapsed_weight += weights[index];
            let cue_end = if index == last {
                end_s
            } else {
                start_s + (end_s - start_s) * elapsed_weight as f64 / total_weight as f64
            };
            let timed = (cue_start, cue_end, chunk);
            cue_start = cue_end;
            timed
        })
        .collect()
}

/// Splits text into roughly `pieces` runs of whole words, never exceeding
/// `max_chars` unless a single word is longer, and closing a run early after
/// punctuation once it is reasonably full.
fn split_subtitle_words(text: &str, pieces: usize, max_chars: usize) -> Vec<String> {
    let words: Vec<&str> = text.split_whitespace().collect();
    if pieces <= 1 && text.chars().count() <= max_chars {
        return vec![words.join(" ")];
    }
    let target = text.chars().count().div_ceil(pieces.max(1));
    let mut chunks = Vec::new();
    let mut current = String::new();
    for word in words {
        let current_len = current.chars().count();
        let next_len = current_len + usize::from(!current.is_empty()) + word.chars().count();
        if !current.is_empty() && (next_len > max_chars || current_len >= target) {
            chunks.push(std::mem::take(&mut current));
        }
        if !current.is_empty() {
            current.push(' ');
        }
        current.push_str(word);
        let ends_clause = word.ends_with([',', '.', ';', ':', '?', '!']);
        if ends_clause && current.chars().count() * 5 >= target * 3 {
            chunks.push(std::mem::take(&mut current));
        }
    }
    if !current.is_empty() {
        chunks.push(current);
    }
    chunks
}

/// Wraps one cue into two balanced lines when it is longer than one line.
fn wrap_subtitle_lines(text: &str) -> String {
    if text.chars().count() <= SUBTITLE_LINE_CHARS {
        return text.to_string();
    }
    let words: Vec<&str> = text.split_whitespace().collect();
    let mut best: Option<(usize, usize)> = None;
    for split in 1..words.len() {
        let first = words[..split].join(" ").chars().count();
        let second = words[split..].join(" ").chars().count();
        let longest = first.max(second);
        if best.map_or(true, |(_, best_longest)| longest < best_longest) {
            best = Some((split, longest));
        }
    }
    match best {
        Some((split, _)) => format!("{}\n{}", words[..split].join(" "), words[split..].join(" ")),
        None => text.to_string(),
    }
}

fn render_srt(segments: &[TranscriptSegment]) -> String {
    subtitle_cues(segments)
        .iter()
        .enumerate()
        .map(|(index, cue)| {
            format!(
                "{}\n{} --> {}\n{}",
                index + 1,
                format_subtitle_timestamp(cue.start_s, ','),
                format_subtitle_timestamp(cue.end_s, ','),
                cue.text,
            )
        })
        .collect::<Vec<_>>()
        .join("\n\n")
}

fn render_vtt(segments: &[TranscriptSegment]) -> String {
    let body = subtitle_cues(segments)
        .iter()
        .map(|cue| {
            format!(
                "{} --> {}\n{}",
                format_subtitle_timestamp(cue.start_s, '.'),
                format_subtitle_timestamp(cue.end_s, '.'),
                cue.text,
            )
        })
        .collect::<Vec<_>>()
        .join("\n\n");
    if body.is_empty() {
        "WEBVTT".to_string()
    } else {
        format!("WEBVTT\n\n{body}")
    }
}

pub(crate) fn render_output(
    result: &BenchmarkResult,
    output_format: OutputFormat,
    clean_output: bool,
) -> Result<String> {
    let mut prepared = result.clone();
    // Preserve intentional wording and paragraph boundaries in reviewed copies.
    let canonical = (prepared.transcript_source == "reviewed" && prepared.timeline.is_none())
        || crate::transcript::timeline::refresh_result(&mut prepared)?;
    if !canonical {
        conversation::prepare(&mut prepared);
    }
    let cleaned_result;
    let effective_result = if clean_output && !canonical {
        cleaned_result = cleaned_benchmark_result(&prepared);
        &cleaned_result
    } else {
        &prepared
    };

    if matches!(output_format, OutputFormat::Json) {
        return serde_json::to_string_pretty(effective_result).map_err(Into::into);
    }
    let mut reading = effective_result.clone();
    if let Some(view) = &effective_result.conversation {
        reading.text = view.text.clone();
        reading.segments = Some(if matches!(output_format, OutputFormat::Subtitle(_)) {
            view.segments.clone()
        } else {
            view.paragraphs.clone()
        });
    }
    let effective_result = &reading;
    let paragraphs = effective_result.conversation.is_some();

    match output_format {
        OutputFormat::Json => serde_json::to_string_pretty(effective_result).map_err(Into::into),
        OutputFormat::Speakers(speakers_format) => Ok(render_speaker_lines(
            require_segments_for_output(effective_result, "speaker-aware text")?,
            speakers_format,
            !paragraphs,
        )
        .join(if paragraphs { "\n\n" } else { "\n" })),
        OutputFormat::Text(TextFormat::Plain) if paragraphs => Ok(effective_result.text.clone()),
        OutputFormat::Text(TextFormat::Plain) => Ok(render_plain_text(effective_result)),
        OutputFormat::Text(TextFormat::Compact) => Ok(render_compact_text(effective_result)),
        OutputFormat::Text(TextFormat::Timestamped) => Ok(render_timestamped_text_lines(
            require_segments_for_output(effective_result, "timestamped text")?,
        )
        .join(if paragraphs { "\n\n" } else { "\n" })),
        OutputFormat::Subtitle(SubtitleFormat::Srt) => Ok(render_srt(require_segments_for_output(
            effective_result,
            "SRT subtitles",
        )?)),
        OutputFormat::Subtitle(SubtitleFormat::Vtt) => Ok(render_vtt(require_segments_for_output(
            effective_result,
            "VTT subtitles",
        )?)),
    }
}

fn require_segments_for_output<'a>(
    result: &'a BenchmarkResult,
    output_name: &str,
) -> Result<&'a [TranscriptSegment]> {
    match result.segments.as_deref() {
        Some(segments) => Ok(segments),
        None if result.text.trim().is_empty() => Ok(&[]),
        None => bail!(
            "{output_name} output requires segment metadata, but only plain transcript text is available"
        ),
    }
}

#[cfg(test)]
mod tests {
    use super::{
        clean_pathological_repeated_words, format_hhmmss, normalize_speaker_label, render_output,
        render_speaker_lines, repeated_word_threshold, subtitle_cues, SUBTITLE_CUE_SECONDS,
        SUBTITLE_LINE_CHARS,
    };
    use crate::types::{
        BenchmarkResult, OutputFormat, SpeakersFormat, SubtitleFormat, TextFormat,
        TranscriptSegment,
    };

    fn sample_result(segments: Vec<TranscriptSegment>) -> BenchmarkResult {
        let text = segments
            .iter()
            .map(|segment| segment.text.as_str())
            .collect::<Vec<_>>()
            .join(" ");
        BenchmarkResult {
            input_source: "input".to_string(),
            model_dir: "model".to_string(),
            audio_path: "audio".to_string(),
            prepared_audio_path: "prepared".to_string(),
            used_ffmpeg_normalization: false,
            used_local_model: true,
            transcript_source: "local-audio-local-model".to_string(),
            audio_seconds: 10.0,
            load_seconds: 1.0,
            timeline: None,
            conversation: None,
            preview_transcribe_seconds: None,
            meeting: None,
            transcribe_seconds: 1.0,
            total_inside_seconds: 2.0,
            seconds_per_audio_second: 0.2,
            realtime_speedup: 5.0,
            text,
            chunk_seconds: Some(120.0),
            chunk_overlap_seconds: 2.0,
            chunk_count: 1,
            chunks: vec![],
            segments: Some(segments),
            speaker_diarization: None,
            model: None,
        }
    }

    #[test]
    fn property_serialized_transcripts_preserve_every_rendering() {
        let mut state = 73u64;
        let alphabet = ['a', 'é', '🦀', '漢', '\n', '\t', '"', '\\', '$', ';'];
        let formats = [
            OutputFormat::Json,
            OutputFormat::Text(TextFormat::Plain),
            OutputFormat::Text(TextFormat::Compact),
            OutputFormat::Text(TextFormat::Timestamped),
            OutputFormat::Speakers(SpeakersFormat::Timestamped),
            OutputFormat::Subtitle(SubtitleFormat::Srt),
            OutputFormat::Subtitle(SubtitleFormat::Vtt),
        ];
        for index in 0..500 {
            let mut text = String::from("Speech: ");
            for _ in 0..index % 60 {
                state = state.wrapping_mul(6364136223846793005).wrapping_add(1);
                text.push(alphabet[state as usize % alphabet.len()]);
            }
            let original = sample_result(vec![TranscriptSegment {
                start_s: index as f64 * 0.123,
                end_s: index as f64 * 0.123 + 1.25,
                text,
                speaker: (index % 2 == 0).then(|| "S1".to_owned()),
            }]);
            let restored: BenchmarkResult =
                serde_json::from_str(&serde_json::to_string(&original).unwrap()).unwrap();
            for format in formats {
                assert_eq!(
                    render_output(&original, format, true).unwrap(),
                    render_output(&restored, format, true).unwrap()
                );
            }
        }
    }

    #[test]
    fn normalize_speaker_label_formats_simple_labels() {
        assert_eq!(normalize_speaker_label("S1", "UNKNOWN"), "SPEAKER_01");
        assert_eq!(
            normalize_speaker_label("SPEAKER_2", "UNKNOWN"),
            "SPEAKER_02"
        );
        assert_eq!(normalize_speaker_label("", "UNKNOWN"), "UNKNOWN");
        assert_eq!(normalize_speaker_label("Speaker 0", "UNKNOWN"), "Speaker 0");
    }

    #[test]
    fn format_hhmmss_truncates_to_whole_seconds() {
        assert_eq!(format_hhmmss(0.0), "00:00:00");
        assert_eq!(format_hhmmss(65.9), "00:01:05");
        assert_eq!(format_hhmmss(3_661.2), "01:01:01");
    }

    #[test]
    fn render_speaker_lines_merges_consecutive_turns() {
        let segments = vec![
            TranscriptSegment {
                start_s: 5.0,
                end_s: 6.0,
                text: "Oi.".to_string(),
                speaker: Some("S1".to_string()),
            },
            TranscriptSegment {
                start_s: 6.0,
                end_s: 7.0,
                text: "Tudo bem?".to_string(),
                speaker: Some("S1".to_string()),
            },
            TranscriptSegment {
                start_s: 8.0,
                end_s: 9.0,
                text: "Tudo.".to_string(),
                speaker: Some("S2".to_string()),
            },
        ];

        assert_eq!(
            render_speaker_lines(&segments, SpeakersFormat::Plain, true),
            vec![
                "SPEAKER_01: Oi. Tudo bem?".to_string(),
                "SPEAKER_02: Tudo.".to_string(),
            ]
        );
    }

    #[test]
    fn render_speaker_lines_can_include_timestamps() {
        let segments = vec![
            TranscriptSegment {
                start_s: 65.9,
                end_s: 67.0,
                text: "Primeira.".to_string(),
                speaker: Some("S1".to_string()),
            },
            TranscriptSegment {
                start_s: 68.0,
                end_s: 70.0,
                text: "Segunda.".to_string(),
                speaker: Some("S1".to_string()),
            },
        ];

        assert_eq!(
            render_speaker_lines(&segments, SpeakersFormat::Timestamped, false),
            vec![
                "00:01:05 - SPEAKER_01: Primeira.".to_string(),
                "00:01:08 - SPEAKER_01: Segunda.".to_string(),
            ]
        );
    }

    #[test]
    fn render_speaker_lines_omits_unknown_label_when_diarization_is_absent() {
        let segments = vec![TranscriptSegment {
            start_s: 65.9,
            end_s: 67.0,
            text: "Primeira.".to_string(),
            speaker: None,
        }];

        assert_eq!(
            render_speaker_lines(&segments, SpeakersFormat::Timestamped, false),
            vec!["00:01:05 - Primeira.".to_string()]
        );
    }

    #[test]
    fn repeated_word_threshold_is_conservative() {
        assert_eq!(repeated_word_threshold("we"), Some(4));
        assert_eq!(repeated_word_threshold("uh"), Some(4));
        assert_eq!(repeated_word_threshold("for"), Some(5));
        assert_eq!(repeated_word_threshold("bitcoin"), None);
    }

    #[test]
    fn clean_pathological_repeated_words_collapses_obvious_runs() {
        assert_eq!(
            clean_pathological_repeated_words(
                "So we we we we we we didn't have time and uh uh uh uh to fix it."
            ),
            "So we... we didn't have time and uh... uh to fix it."
        );
    }

    #[test]
    fn clean_pathological_repeated_words_leaves_normal_repetition_alone() {
        assert_eq!(
            clean_pathological_repeated_words("no no no maybe bitcoin bitcoin"),
            "no no no maybe bitcoin bitcoin"
        );
    }

    #[test]
    fn render_output_supports_plain_text() {
        let result = sample_result(vec![
            TranscriptSegment {
                start_s: 0.0,
                end_s: 1.0,
                text: "Primeira frase.".to_string(),
                speaker: None,
            },
            TranscriptSegment {
                start_s: 1.0,
                end_s: 2.0,
                text: "Segunda frase.".to_string(),
                speaker: None,
            },
        ]);

        assert_eq!(
            render_output(&result, OutputFormat::Text(TextFormat::Plain), false).unwrap(),
            "Primeira frase.\nSegunda frase."
        );
    }

    #[test]
    fn render_output_plain_text_falls_back_to_result_text_without_segments() {
        let result = BenchmarkResult {
            input_source: "input.wav".to_string(),
            model_dir: "model".to_string(),
            audio_path: "input.wav".to_string(),
            prepared_audio_path: "input.wav".to_string(),
            used_ffmpeg_normalization: false,
            used_local_model: true,
            transcript_source: "local".to_string(),
            audio_seconds: 1.0,
            load_seconds: 0.1,
            timeline: None,
            conversation: None,
            preview_transcribe_seconds: None,
            meeting: None,
            transcribe_seconds: 0.2,
            total_inside_seconds: 0.3,
            seconds_per_audio_second: 0.3,
            realtime_speedup: 3.33,
            text: "Primeira frase.\nSegunda frase.".to_string(),
            chunk_seconds: None,
            chunk_overlap_seconds: 0.0,
            chunk_count: 1,
            chunks: vec![],
            segments: None,
            speaker_diarization: None,
            model: None,
        };

        assert_eq!(
            render_output(&result, OutputFormat::Text(TextFormat::Plain), false).unwrap(),
            "Primeira frase.\nSegunda frase."
        );
    }

    #[test]
    fn render_output_requires_segments_for_segment_driven_formats() {
        let result = BenchmarkResult {
            input_source: "input.wav".to_string(),
            model_dir: "model".to_string(),
            audio_path: "input.wav".to_string(),
            prepared_audio_path: "input.wav".to_string(),
            used_ffmpeg_normalization: false,
            used_local_model: true,
            transcript_source: "local".to_string(),
            audio_seconds: 1.0,
            load_seconds: 0.1,
            timeline: None,
            conversation: None,
            preview_transcribe_seconds: None,
            meeting: None,
            transcribe_seconds: 0.2,
            total_inside_seconds: 0.3,
            seconds_per_audio_second: 0.3,
            realtime_speedup: 3.33,
            text: "Primeira frase.\nSegunda frase.".to_string(),
            chunk_seconds: None,
            chunk_overlap_seconds: 0.0,
            chunk_count: 1,
            chunks: vec![],
            segments: None,
            speaker_diarization: None,
            model: None,
        };

        for output_format in [
            OutputFormat::Speakers(SpeakersFormat::Timestamped),
            OutputFormat::Text(TextFormat::Timestamped),
            OutputFormat::Subtitle(SubtitleFormat::Srt),
            OutputFormat::Subtitle(SubtitleFormat::Vtt),
        ] {
            let error = render_output(&result, output_format, false).unwrap_err();
            assert!(error.to_string().contains(
                "requires segment metadata, but only plain transcript text is available"
            ));
        }
    }

    #[test]
    fn render_output_supports_compact_text() {
        let result = sample_result(vec![
            TranscriptSegment {
                start_s: 0.0,
                end_s: 1.0,
                text: "Primeira frase.".to_string(),
                speaker: None,
            },
            TranscriptSegment {
                start_s: 1.0,
                end_s: 2.0,
                text: "Segunda frase.".to_string(),
                speaker: None,
            },
        ]);

        assert_eq!(
            render_output(&result, OutputFormat::Text(TextFormat::Compact), false).unwrap(),
            "Primeira frase. Segunda frase."
        );
    }

    #[test]
    fn render_output_supports_timestamped_text() {
        let result = sample_result(vec![
            TranscriptSegment {
                start_s: 5.0,
                end_s: 6.0,
                text: "Primeira frase.".to_string(),
                speaker: None,
            },
            TranscriptSegment {
                start_s: 65.9,
                end_s: 67.0,
                text: "Segunda frase.".to_string(),
                speaker: None,
            },
        ]);

        assert_eq!(
            render_output(&result, OutputFormat::Text(TextFormat::Timestamped), false).unwrap(),
            "00:00:05 - Primeira frase.\n00:01:05 - Segunda frase."
        );
    }

    #[test]
    fn render_output_supports_srt_subtitles() {
        let result = sample_result(vec![
            TranscriptSegment {
                start_s: 1.25,
                end_s: 3.0,
                text: "Hello world".to_string(),
                speaker: Some("S1".to_string()),
            },
            TranscriptSegment {
                start_s: 4.0,
                end_s: 4.5,
                text: "Second line".to_string(),
                speaker: None,
            },
        ]);

        assert_eq!(
            render_output(&result, OutputFormat::Subtitle(SubtitleFormat::Srt), false).unwrap(),
            "1\n00:00:01,250 --> 00:00:03,000\nSPEAKER_01: Hello world\n\n2\n00:00:04,000 --> 00:00:04,500\nSecond line"
        );
    }

    #[test]
    fn subtitle_cues_split_long_segments_into_readable_timed_pieces() {
        let text = "Quando você senta para meditar e a mente começa a correr de um pensamento para outro sem parar, você tenta trazer a atenção de volta para a respiração mas logo em seguida já está pensando no trabalho e nas contas.";
        let segments = vec![TranscriptSegment {
            start_s: 10.0,
            end_s: 35.0,
            text: text.to_string(),
            speaker: None,
        }];

        let cues = subtitle_cues(&segments);

        assert!(
            cues.len() >= 4,
            "expected at least 4 cues, got {}",
            cues.len()
        );
        assert_eq!(cues.first().unwrap().start_s, 10.0);
        assert_eq!(cues.last().unwrap().end_s, 35.0);
        for pair in cues.windows(2) {
            assert_eq!(pair[0].end_s, pair[1].start_s);
        }
        for cue in &cues {
            assert!(cue.end_s > cue.start_s);
            assert!(cue.end_s - cue.start_s <= SUBTITLE_CUE_SECONDS + 1e-9);
            let lines: Vec<&str> = cue.text.lines().collect();
            assert!(lines.len() <= 2, "too many lines: {:?}", cue.text);
            for line in lines {
                assert!(
                    line.chars().count() <= SUBTITLE_LINE_CHARS,
                    "line too long: {line:?}"
                );
            }
        }
        let rejoined = cues
            .iter()
            .map(|cue| cue.text.replace('\n', " "))
            .collect::<Vec<_>>()
            .join(" ");
        assert_eq!(rejoined, text);
    }

    #[test]
    fn subtitle_cues_keep_short_segments_whole_and_wrap_two_lines() {
        let segments = vec![TranscriptSegment {
            start_s: 0.0,
            end_s: 4.0,
            text: "This sentence is a little longer than one subtitle line.".to_string(),
            speaker: None,
        }];

        let cues = subtitle_cues(&segments);

        assert_eq!(cues.len(), 1);
        assert_eq!(
            cues[0].text,
            "This sentence is a little\nlonger than one subtitle line."
        );
    }

    #[test]
    fn subtitle_cues_keep_speaker_label_on_each_piece() {
        let segments = vec![TranscriptSegment {
            start_s: 0.0,
            end_s: 16.0,
            text: "one two three four five six seven eight nine ten eleven twelve".to_string(),
            speaker: Some("S2".to_string()),
        }];

        let cues = subtitle_cues(&segments);

        assert!(cues.len() >= 3);
        assert!(cues.iter().all(|cue| cue.text.starts_with("SPEAKER_02:")));
    }

    #[test]
    fn render_output_supports_vtt_subtitles() {
        let result = sample_result(vec![TranscriptSegment {
            start_s: 1.25,
            end_s: 3.0,
            text: "Hello world".to_string(),
            speaker: Some("S1".to_string()),
        }]);

        assert_eq!(
            render_output(&result, OutputFormat::Subtitle(SubtitleFormat::Vtt), false).unwrap(),
            "WEBVTT\n\n00:00:01.250 --> 00:00:03.000\nSPEAKER_01: Hello world"
        );
    }

    #[test]
    fn render_output_json_preserves_core_schema_and_omits_optional_fields() {
        let result = BenchmarkResult {
            input_source: "input.wav".to_string(),
            model_dir: "model".to_string(),
            audio_path: "input.wav".to_string(),
            prepared_audio_path: "prepared.wav".to_string(),
            used_ffmpeg_normalization: false,
            used_local_model: true,
            transcript_source: "local".to_string(),
            audio_seconds: 1.0,
            load_seconds: 0.1,
            timeline: None,
            conversation: None,
            preview_transcribe_seconds: None,
            meeting: None,
            transcribe_seconds: 0.2,
            total_inside_seconds: 0.3,
            seconds_per_audio_second: 0.3,
            realtime_speedup: 3.33,
            text: "Primeira frase.".to_string(),
            chunk_seconds: None,
            chunk_overlap_seconds: 0.0,
            chunk_count: 1,
            chunks: vec![],
            segments: None,
            speaker_diarization: None,
            model: None,
        };

        let rendered = render_output(&result, OutputFormat::Json, false).unwrap();
        let payload: serde_json::Value = serde_json::from_str(&rendered).unwrap();

        assert_eq!(payload["input_source"], "input.wav");
        assert_eq!(payload["prepared_audio_path"], "prepared.wav");
        assert_eq!(payload["used_ffmpeg_normalization"], false);
        assert_eq!(payload["used_local_model"], true);
        assert_eq!(payload["transcript_source"], "local");
        assert_eq!(payload["audio_seconds"], 1.0);
        assert_eq!(payload["chunk_overlap_seconds"], 0.0);
        assert_eq!(payload["chunk_count"], 1);
        assert!(payload.get("segments").is_none());
        assert!(payload.get("speaker_diarization").is_none());
    }

    #[test]
    fn render_output_subtitles_skip_invalid_segments() {
        let result = sample_result(vec![
            TranscriptSegment {
                start_s: 5.0,
                end_s: 5.0,
                text: "Sem duracao.".to_string(),
                speaker: Some("S1".to_string()),
            },
            TranscriptSegment {
                start_s: 6.0,
                end_s: 7.0,
                text: "   ".to_string(),
                speaker: Some("S1".to_string()),
            },
            TranscriptSegment {
                start_s: 8.0,
                end_s: 9.5,
                text: "Valida.".to_string(),
                speaker: Some("S2".to_string()),
            },
        ]);

        assert_eq!(
            render_output(&result, OutputFormat::Subtitle(SubtitleFormat::Srt), false).unwrap(),
            "1\n00:00:08,000 --> 00:00:09,500\nSPEAKER_02: Valida."
        );
        assert_eq!(
            render_output(&result, OutputFormat::Subtitle(SubtitleFormat::Vtt), false).unwrap(),
            "WEBVTT\n\n00:00:08.000 --> 00:00:09.500\nSPEAKER_02: Valida."
        );
    }

    #[test]
    fn render_output_can_clean_textual_repetition() {
        let result = sample_result(vec![TranscriptSegment {
            start_s: 1.25,
            end_s: 3.0,
            text: "So we we we we we didn't have time.".to_string(),
            speaker: Some("S1".to_string()),
        }]);

        assert_eq!(
            render_output(&result, OutputFormat::Text(TextFormat::Plain), true).unwrap(),
            "So we... we didn't have time."
        );
        let rendered_json = render_output(&result, OutputFormat::Json, true).unwrap();
        assert!(rendered_json.contains("\"So we... we didn't have time.\""));
    }

    #[test]
    fn render_output_can_clean_speakers_output() {
        let result = sample_result(vec![TranscriptSegment {
            start_s: 65.9,
            end_s: 67.0,
            text: "So we we we we we didn't have time.".to_string(),
            speaker: Some("S1".to_string()),
        }]);

        assert_eq!(
            render_output(
                &result,
                OutputFormat::Speakers(SpeakersFormat::Timestamped),
                true
            )
            .unwrap(),
            "00:01:05 - SPEAKER_01: So we... we didn't have time."
        );
    }

    #[test]
    fn render_output_can_clean_srt_subtitles() {
        let result = sample_result(vec![TranscriptSegment {
            start_s: 1.25,
            end_s: 3.0,
            text: "So we we we we we didn't have time.".to_string(),
            speaker: Some("S1".to_string()),
        }]);

        assert_eq!(
            render_output(&result, OutputFormat::Subtitle(SubtitleFormat::Srt), true).unwrap(),
            "1\n00:00:01,250 --> 00:00:03,000\nSPEAKER_01: So we... we didn't have time."
        );
    }

    #[test]
    fn render_output_can_clean_vtt_subtitles() {
        let result = sample_result(vec![TranscriptSegment {
            start_s: 1.25,
            end_s: 3.0,
            text: "So we we we we we didn't have time.".to_string(),
            speaker: Some("S1".to_string()),
        }]);

        assert_eq!(
            render_output(&result, OutputFormat::Subtitle(SubtitleFormat::Vtt), true).unwrap(),
            "WEBVTT\n\n00:00:01.250 --> 00:00:03.000\nSPEAKER_01: So we... we didn't have time."
        );
    }

    #[test]
    fn first_unlabeled_turn_keeps_its_start_time() {
        let segments = vec![TranscriptSegment {
            start_s: 5.0,
            end_s: 6.0,
            text: "Opening line".to_string(),
            speaker: None,
        }];
        assert_eq!(
            render_speaker_lines(&segments, SpeakersFormat::Timestamped, true),
            vec!["00:00:05 - Opening line"]
        );
    }
}
