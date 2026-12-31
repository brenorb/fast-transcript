//! Owned incremental speaker worker. No device access or second speech engine.

use super::attribution::Turn;
use crate::meeting_store::Track;
use crate::types::BenchmarkResult;
use anyhow::{bail, Context, Result};
use serde::Deserialize;
use std::collections::{BTreeSet, VecDeque};
use std::io::{BufRead, BufReader, Read, Write};
use std::ops::Range;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{self, Receiver, SyncSender};
use std::time::{Duration, Instant};

/// Requests queued for saved audio, so detection keeps working while the caller
/// recognizes speech. Live audio keeps one request in flight.
const REPLAY_QUEUE: usize = 40;

#[derive(Deserialize)]
struct Reply {
    version: u32,
    #[serde(rename = "type")]
    kind: String,
    #[serde(default)]
    system_only: bool,
    #[serde(default)]
    refined: bool,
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
    // Unanswered requests, oldest first. The time is when each became the oldest.
    waiting: VecDeque<(u64, Instant)>,
    sent: u64,
    began: Instant,
    ready: bool,
    system_only: bool,
    refined: bool,
    microphone: [Turn; 1],
    finish_sent: bool,
    complete: bool,
    position: u64,
    confirmed: Option<u64>,
    confirmed_at: Instant,
    turns: Vec<Turn>,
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
        let (send, receive) = mpsc::sync_channel(REPLAY_QUEUE + 1);
        let failure = send.clone();
        std::thread::spawn(move || {
            let mut reader = BufReader::new(output);
            loop {
                let mut line = String::new();
                let result = (|| {
                    let count = (&mut reader)
                        .take(8 * 1024 * 1024 + 1)
                        .read_line(&mut line)?;
                    if count == 0 {
                        return Ok(None);
                    }
                    if count > 8 * 1024 * 1024 || !line.ends_with('\n') {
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
        let (requests, messages) = mpsc::sync_channel::<serde_json::Value>(REPLAY_QUEUE);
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
            waiting: VecDeque::new(),
            sent: 0,
            began: Instant::now(),
            ready: false,
            system_only: false,
            refined: false,
            microphone: [Turn {
                start_s: 0.,
                end_s: 0.,
                speaker: "Microphone".into(),
            }],
            finish_sent: false,
            complete: false,
            position: 0,
            confirmed: None,
            confirmed_at: Instant::now(),
            turns: Vec::new(),
        }))
    }

    pub fn complete(&self) -> bool {
        self.complete
    }

    /// The microphone has its own identity and is not part of detection.
    pub fn separates_microphone(&self) -> bool {
        self.system_only
    }

    pub fn turns(&self, track: Track) -> &[Turn] {
        if self.system_only && track == Track::Microphone {
            &self.microphone
        } else {
            &self.turns
        }
    }

    pub fn confirmation(&self) -> (u64, bool) {
        (
            self.confirmed.unwrap_or(0),
            // A healthy ten-second embedding window must not trigger stale mode.
            self.confirmed_at.elapsed()
                > Duration::from_secs(if self.system_only { 15 } else { 8 }),
        )
    }

    /// Requests in flight are bounded. Capture and first ASR text never wait for
    /// speaker model downloading or for a blocked helper pipe.
    pub fn advance(
        &mut self,
        directory: &Path,
        positions: [u64; 2],
        final_audio: bool,
    ) -> Result<Option<Range<u64>>> {
        self.microphone[0].end_s = positions[0] as f64 / crate::SAMPLE_RATE as f64;
        let mut changed: Option<Range<u64>> = None;
        // The helper exits after its last reply, so an exit is a failure only once
        // every reply it left behind has been read.
        let exited = self.child.try_wait()?;
        loop {
            let reply = if exited.is_some() && !self.waiting.is_empty() {
                self.output.recv_timeout(Duration::from_secs(1)).ok()
            } else {
                self.output.try_recv().ok()
            };
            let Some(reply) = reply else { break };
            let reply = reply?;
            if reply.version != 1 {
                bail!("unsupported speaker protocol")
            }
            if reply.kind == "ready" && !self.ready {
                self.system_only = reply.system_only;
                self.ready = true;
                continue;
            }
            let (expected, _) = self
                .waiting
                .pop_front()
                .context("unsolicited speaker response")?;
            // Finish is always the last request.
            let finished = self.finish_sent && self.waiting.is_empty();
            if let Some((_, began)) = self.waiting.front_mut() {
                *began = Instant::now();
            }
            if reply.processed_frames != Some(expected)
                || reply.kind != if finished { "completed" } else { "update" }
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
                            .is_some_and(|n| (1..=10000).contains(&n))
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
            self.complete = finished;
            self.refined = self.complete && reply.refined;
            let start = (first * crate::SAMPLE_RATE as f64).floor() as u64;
            changed = Some(match changed {
                Some(previous) => previous.start.min(start)..previous.end.max(expected),
                None => start..expected,
            });
        }
        if self.complete {
            return Ok(changed);
        }
        if let Some(status) = exited {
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
        if let Some((_, began)) = self.waiting.front() {
            let finishing = self.finish_sent && self.waiting.len() == 1;
            if began.elapsed() > Duration::from_secs(if finishing { 300 } else { 30 }) {
                bail!("speaker inference timed out")
            }
        }
        let available = if self.system_only {
            positions[1]
        } else if final_audio {
            positions.into_iter().max().unwrap()
        } else {
            positions.into_iter().min().unwrap()
        };
        let queue = if final_audio { REPLAY_QUEUE } else { 1 };
        while self.sent < available && self.waiting.len() < queue {
            let end = available.min(self.sent + crate::SAMPLE_RATE as u64);
            // Keep live requests at one second; finish can flush a short tail.
            if !final_audio && end - self.sent < crate::SAMPLE_RATE as u64 {
                return Ok(changed);
            }
            let mut mono = vec![0f32; (end - self.sent) as usize];
            for (index, track) in [Track::Microphone, Track::System].into_iter().enumerate() {
                if self.system_only && track == Track::Microphone {
                    continue;
                }
                let count = positions[index]
                    .saturating_sub(self.sent)
                    .min(end - self.sent) as usize;
                if count == 0 {
                    continue;
                }
                let audio = crate::meeting_store::read_frames(directory, track, self.sent, count)?;
                if audio.len() != count {
                    bail!("speaker audio was truncated")
                }
                for (mixed, value) in mono.iter_mut().zip(audio) {
                    *mixed += value as f32 / if self.system_only { 32768. } else { 65536. };
                }
            }
            self.send(
                serde_json::json!({"action":"audio","start_frame":self.sent,"samples":mono}),
                end,
            )?;
        }
        if final_audio && self.sent >= available && !self.finish_sent && self.waiting.len() < queue
        {
            self.send(serde_json::json!({"action":"finish"}), self.sent)?;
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
        self.waiting.push_back((end, Instant::now()));
        self.sent = end;
        Ok(())
    }

    pub fn metadata(&self, result: &mut BenchmarkResult) {
        result.speaker_diarization = Some(crate::diarization::SpeakerDiarizationMetadata {
            backend: match (self.system_only, self.refined) {
                (true, true) => "FluidAudio offline VBx (system)",
                (true, false) if self.position >= 30 * crate::SAMPLE_RATE as u64 => {
                    "FluidAudio WeSpeaker (system)"
                }
                (true, false) => "FluidAudio LS-EEND DIHARD III (system)",
                _ => "FluidAudio LS-EEND DIHARD III streaming (500ms)",
            }
            .into(),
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
