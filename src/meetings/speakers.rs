//! Owned incremental speaker worker. No device access or second speech engine.

use super::attribution::{self, Region, Turn};
use crate::engine::LoadedEngine;
use crate::meeting_store::Track;
use crate::types::{BenchmarkResult, TranscriptSegment};
use anyhow::{bail, Context, Result};
use serde::Deserialize;
use std::collections::{BTreeSet, HashMap};
use std::io::{BufRead, BufReader, Read, Write};
use std::ops::Range;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{self, Receiver, SyncSender};
use std::time::{Duration, Instant};

#[derive(Deserialize)]
struct Reply {
    version: u32,
    #[serde(rename = "type")]
    kind: String,
    processed_frames: Option<u64>,
    confirmed_frames: Option<u64>,
    replace_from_s: Option<f64>,
    #[serde(default)]
    turns: Vec<Turn>,
}

pub(super) struct Speakers {
    child: Child,
    input: Option<SyncSender<serde_json::Value>>,
    output: Receiver<Result<Reply>>,
    diagnostics: tempfile::NamedTempFile,
    waiting: Option<(u64, Instant)>,
    began: Instant,
    ready: bool,
    finish_sent: bool,
    complete: bool,
    position: u64,
    confirmed: Option<u64>,
    confirmed_at: Instant,
    turns: Vec<Turn>,
    cache: HashMap<String, Vec<TranscriptSegment>>,
    extra_seconds: f64,
    preview_seconds: f64,
}

fn binary() -> Option<PathBuf> {
    if let Some(path) = std::env::var_os("FSCRIPT_MEETING_SPEAKERS_BINARY") {
        return Some(path.into());
    }
    if !cfg!(target_os = "macos") {
        return None;
    }
    let executable = std::env::current_exe().ok()?.canonicalize().ok()?;
    let directory = executable.parent()?;
    [
        directory.join("FastTranscriptSpeakers"),
        directory.join("../libexec/FastTranscriptSpeakers"),
    ]
    .into_iter()
    .find(|path| crate::executables::is_executable_file(path))
}

impl Speakers {
    pub fn start() -> Result<Option<Self>> {
        let Some(binary) = binary() else {
            return Ok(None);
        };
        let diagnostics = tempfile::NamedTempFile::new()?;
        let mut child = Command::new(binary)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::from(diagnostics.reopen()?))
            .spawn()
            .context("cannot start local speaker worker")?;
        let output = child.stdout.take().context("speaker stdout unavailable")?;
        let mut input = child.stdin.take().context("speaker stdin unavailable")?;
        let (send, receive) = mpsc::sync_channel(16);
        let failure = send.clone();
        std::thread::spawn(move || {
            let mut reader = BufReader::new(output);
            loop {
                let mut line = String::new();
                let result = (|| {
                    let count = (&mut reader).take(512 * 1024 + 1).read_line(&mut line)?;
                    if count == 0 {
                        return Ok(None);
                    }
                    if count > 512 * 1024 || !line.ends_with('\n') {
                        bail!("invalid speaker response framing")
                    }
                    Ok(Some(serde_json::from_str::<Reply>(&line)?))
                })();
                match result {
                    Ok(Some(reply)) => {
                        if send.send(Ok(reply)).is_err() {
                            break;
                        }
                    }
                    Ok(None) => break,
                    Err(error) => {
                        let _ = send.send(Err(error));
                        break;
                    }
                }
            }
        });
        let (requests, messages) = mpsc::sync_channel::<serde_json::Value>(1);
        std::thread::spawn(move || {
            for request in messages {
                let result = (|| {
                    serde_json::to_writer(&mut input, &request)?;
                    input.write_all(b"\n")?;
                    input.flush()?;
                    Ok(())
                })();
                if let Err(error) = result {
                    let _ = failure.send(Err(error));
                    break;
                }
            }
        });
        Ok(Some(Self {
            child,
            input: Some(requests),
            output: receive,
            diagnostics,
            waiting: None,
            began: Instant::now(),
            ready: false,
            finish_sent: false,
            complete: false,
            position: 0,
            confirmed: None,
            confirmed_at: Instant::now(),
            turns: Vec::new(),
            cache: HashMap::new(),
            extra_seconds: 0.,
            preview_seconds: 0.,
        }))
    }

    pub fn complete(&self) -> bool {
        self.complete
    }

    pub fn turns(&self) -> &[Turn] {
        &self.turns
    }

    pub fn confirmation(&self) -> (u64, bool) {
        (
            self.confirmed.unwrap_or(0),
            self.confirmed_at.elapsed() > Duration::from_secs(8),
        )
    }

    /// One bounded in-flight request. Capture and first ASR text never wait for
    /// speaker model downloading or for a blocked helper pipe.
    pub fn advance(
        &mut self,
        directory: &Path,
        positions: [u64; 2],
        final_audio: bool,
    ) -> Result<Option<Range<u64>>> {
        let mut changed: Option<Range<u64>> = None;
        while let Ok(reply) = self.output.try_recv() {
            let reply = reply?;
            if reply.version != 1 {
                bail!("unsupported speaker protocol")
            }
            if reply.kind == "ready" && !self.ready {
                self.ready = true;
                continue;
            }
            let (expected, _) = self
                .waiting
                .take()
                .context("unsolicited speaker response")?;
            if reply.processed_frames != Some(expected)
                || reply.kind
                    != if self.finish_sent {
                        "completed"
                    } else {
                        "update"
                    }
            {
                bail!("speaker response does not match its audio request");
            }
            if reply
                .confirmed_frames
                .is_some_and(|cursor| cursor > expected || cursor < self.confirmed.unwrap_or(0))
                || (self.confirmed.is_some() && reply.confirmed_frames.is_none())
            {
                bail!("speaker response contains an invalid confirmation cursor");
            }
            let duration = expected as f64 / crate::SAMPLE_RATE as f64;
            let first = reply
                .replace_from_s
                .context("speaker response has no replacement cursor")?;
            if !first.is_finite()
                || first < 0.
                || first > duration
                || reply.turns.iter().any(|t| {
                    !t.start_s.is_finite()
                        || !t.end_s.is_finite()
                        || t.start_s < first
                        || t.end_s > duration
                        || t.end_s <= t.start_s
                        || !t
                            .speaker
                            .strip_prefix("Speaker ")
                            .and_then(|n| n.parse::<u32>().ok())
                            .is_some_and(|n| (1..=10).contains(&n))
                })
            {
                bail!("speaker response contains invalid turns");
            }
            self.turns.retain_mut(|turn| {
                turn.end_s = turn.end_s.min(first);
                turn.end_s > turn.start_s
            });
            self.turns.extend(reply.turns);
            self.position = expected;
            if reply
                .confirmed_frames
                .is_some_and(|cursor| cursor > self.confirmed.unwrap_or(0))
            {
                self.confirmed_at = Instant::now();
            }
            self.confirmed = reply.confirmed_frames;
            self.complete = self.finish_sent;
            let start = (first * crate::SAMPLE_RATE as f64).floor() as u64;
            changed = Some(match changed {
                Some(previous) => previous.start.min(start)..previous.end.max(expected),
                None => start..expected,
            });
        }
        if self.complete {
            return Ok(changed);
        }
        if let Some(status) = self.child.try_wait()? {
            let diagnostic = std::fs::read_to_string(self.diagnostics.path()).unwrap_or_default();
            bail!(
                "speaker worker exited ({status}): {}",
                diagnostic.chars().take(2000).collect::<String>()
            );
        }
        if !self.ready {
            if self.began.elapsed() > Duration::from_secs(120) {
                bail!("speaker model setup timed out")
            }
            return Ok(changed);
        }
        if let Some((_, began)) = self.waiting {
            if began.elapsed() > Duration::from_secs(30) {
                bail!("speaker inference timed out")
            }
            return Ok(changed);
        }
        let available = if final_audio {
            positions.into_iter().max().unwrap()
        } else {
            positions.into_iter().min().unwrap()
        };
        if self.position < available {
            let end = available.min(self.position + crate::SAMPLE_RATE as u64);
            // Keep live requests at one second; finish can flush a short tail.
            if !final_audio && end - self.position < crate::SAMPLE_RATE as u64 {
                return Ok(changed);
            }
            let mut mono = vec![0f32; (end - self.position) as usize];
            for (index, track) in [Track::Microphone, Track::System].into_iter().enumerate() {
                let count = positions[index]
                    .saturating_sub(self.position)
                    .min(end - self.position) as usize;
                if count == 0 {
                    continue;
                }
                let audio =
                    crate::meeting_store::read_frames(directory, track, self.position, count)?;
                if audio.len() != count {
                    bail!("speaker audio was truncated")
                }
                for (mixed, value) in mono.iter_mut().zip(audio) {
                    *mixed += value as f32 / 65536.;
                }
            }
            self.send(
                serde_json::json!({"action":"audio","start_frame":self.position,"samples":mono}),
                end,
            )?;
        } else if final_audio {
            self.send(serde_json::json!({"action":"finish"}), self.position)?;
            self.finish_sent = true;
        }
        Ok(changed)
    }

    fn send(&mut self, request: serde_json::Value, end: u64) -> Result<()> {
        self.input
            .as_ref()
            .context("speaker input closed")?
            .try_send(request)
            .context("speaker request queue unavailable")?;
        self.waiting = Some((end, Instant::now()));
        Ok(())
    }

    pub fn decorate(
        &mut self,
        result: &mut BenchmarkResult,
        directory: &Path,
        loaded: &mut LoadedEngine,
    ) -> Result<()> {
        let through = (self.position as f64 / crate::SAMPLE_RATE as f64
            - if self.complete { 0. } else { 2. })
        .max(0.);
        if self.turns.is_empty() || through == 0. {
            return Ok(());
        }
        let mut identified = Vec::new();
        let mut current_keys = BTreeSet::new();
        // Cover received audio, not just ASR cue bounds. A coarse multilingual
        // cue can omit speech from its timestamps; speaker turns must still get
        // their audio recognized. Raw ASR cues remain unchanged in result.
        for (track, label) in [(Track::Microphone, "Microphone"), (Track::System, "System")] {
            let retained = std::fs::metadata(directory.join(track.filename()))?.len() / 2;
            let end = through.min(retained as f64 / crate::SAMPLE_RATE as f64);
            if end <= 0. {
                continue;
            }
            let whole = TranscriptSegment {
                start_s: 0.,
                end_s: end,
                text: String::new(),
                speaker: None,
            };
            let partition = attribution::regions(&whole, &self.turns);
            let mut attributed = Vec::new();
            for region in &partition {
                let mut first = region.start_s;
                while first < region.end_s {
                    let end = region.end_s.min(first + 8.);
                    let read_start = (first - 0.5).max(region.start_s);
                    let start_frame = (read_start * crate::SAMPLE_RATE as f64).round() as u64;
                    let end_frame = (end * crate::SAMPLE_RATE as f64).round() as u64;
                    if end_frame <= start_frame {
                        first = end;
                        continue;
                    }
                    let key = format!("{track:?}:{start_frame}:{end_frame}:{:?}", region.speaker);
                    current_keys.insert(key.clone());
                    if !self.cache.contains_key(&key) {
                        let bounded = Region {
                            start_s: read_start,
                            end_s: end,
                            speaker: region.speaker.clone(),
                        };
                        let segments = attribution::attribute(&whole, &[bounded], |part| {
                            let audio = crate::meeting_store::read_frames(
                                directory,
                                track,
                                start_frame,
                                (end_frame - start_frame) as usize,
                            )?;
                            if audio.len() as u64 != end_frame - start_frame {
                                bail!("speaker region audio was truncated")
                            }
                            if audio.iter().all(|sample| *sample == 0) {
                                return Ok(Vec::new());
                            }
                            let samples: Vec<_> = audio
                                .into_iter()
                                .map(|v| v as f32 / i16::MAX as f32)
                                .collect();
                            let mut outcome = crate::inference::InferenceOutcome::default();
                            outcome.decode_chunk(loaded.engine.as_mut(), &samples, 0, false)?;
                            self.extra_seconds += outcome.transcribe_seconds;
                            for segment in &mut outcome.segments {
                                segment.start_s += part.start_s;
                                segment.end_s += part.start_s;
                            }
                            Ok(outcome.segments)
                        })?;
                        self.cache.insert(key.clone(), segments);
                    }
                    crate::transcript::merge_transcript_segments(
                        &mut attributed,
                        self.cache[&key]
                            .iter()
                            .filter(|s| !s.text.is_empty())
                            .cloned()
                            .collect(),
                    );
                    first = end;
                }
            }
            for segment in attributed {
                let identity = segment.speaker.clone();
                let mut source = segment;
                source.speaker = Some(label.into());
                identified.push((source, identity));
            }
        }
        self.cache.retain(|key, _| current_keys.contains(key));
        if !self.complete {
            self.preview_seconds = self.extra_seconds;
        }
        // Keep the fast original preview until the speaker view has any words.
        if !identified.is_empty() {
            result.conversation = Some(crate::output::conversation::from_identified_channels(
                &identified,
            ));
        }
        result.transcribe_seconds += self.extra_seconds;
        result.total_inside_seconds += self.extra_seconds;
        if let Some(preview) = &mut result.preview_transcribe_seconds {
            *preview += self.preview_seconds;
        }
        if result.audio_seconds > 0. && result.total_inside_seconds > 0. {
            result.seconds_per_audio_second = result.total_inside_seconds / result.audio_seconds;
            result.realtime_speedup = result.audio_seconds / result.total_inside_seconds;
        }
        self.metadata(result);
        Ok(())
    }

    pub fn metadata(&self, result: &mut BenchmarkResult) {
        result.speaker_diarization = Some(crate::diarization::SpeakerDiarizationMetadata {
            backend: "FluidAudio LS-EEND DIHARD III streaming (500ms)".into(),
            requested_num_speakers: None,
            detected_speaker_count: Some(
                self.turns
                    .iter()
                    .map(|t| &t.speaker)
                    .collect::<BTreeSet<_>>()
                    .len(),
            ),
            segment_count: self.turns.len(),
        });
    }
}

impl Drop for Speakers {
    fn drop(&mut self) {
        self.input.take();
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
