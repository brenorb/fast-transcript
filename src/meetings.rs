//! Foreground meeting service. The desktop uses this exact CLI protocol.

use anyhow::{bail, Context, Result};
use serde::{Deserialize, Serialize};
use std::io::{self, BufRead, BufReader, IsTerminal, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use crate::engine::LoadedEngine;
use crate::inference::InferenceOutcome;
use crate::meeting_capture::{Capture, Stop};
use crate::meeting_store::{SavedSession, Track};
use crate::session_events::Events;
use crate::types::{BenchmarkResult, CliArgs, PreparedAudio};

mod attribution;
mod schedule;
mod speakers;

static STOP: AtomicBool = AtomicBool::new(false);
extern "C" fn signal(_: std::ffi::c_int) {
    STOP.store(true, Ordering::Relaxed);
}
fn signalled() -> bool {
    STOP.load(Ordering::Relaxed)
}

pub(crate) struct Options {
    pub(crate) args: CliArgs,
    pub(crate) control: bool,
    pub(crate) json: bool,
    pub(crate) duration: Option<Duration>,
    pub(crate) output_directory: PathBuf,
    pub(crate) saved_directory: Option<PathBuf>,
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum Request {
    Start,
    Stop,
    Cancel,
    Shutdown,
}

#[derive(Default)]
struct Controller {
    stop: Mutex<Option<Arc<Stop>>>,
    requested: AtomicBool,
    cancelled: AtomicBool,
}

impl Controller {
    fn finish(&self, cancel: bool) {
        let current = self.stop.lock().unwrap();
        if cancel {
            self.cancelled.store(true, Ordering::SeqCst);
        }
        self.requested.store(true, Ordering::SeqCst);
        if let Some(stop) = current.as_ref() {
            stop.request();
        }
    }

    fn attach(&self, stop: Arc<Stop>) {
        let mut current = self.stop.lock().unwrap();
        if self.requested.load(Ordering::SeqCst) {
            stop.request();
        }
        *current = Some(stop);
    }
}

fn input(controller: Arc<Controller>) -> mpsc::Receiver<Result<Request>> {
    let (send, receive) = mpsc::sync_channel(16);
    std::thread::spawn(move || {
        let mut stdin = io::stdin().lock();
        loop {
            let mut line = String::new();
            let request = match (&mut stdin).take(65537).read_line(&mut line) {
                Ok(0) if controller.requested.load(Ordering::SeqCst) => break,
                Ok(0) => Err(anyhow::anyhow!(
                    "meeting controller closed before completion"
                )),
                Ok(_) if line.len() > 65536 || !line.ends_with('\n') => Err(anyhow::anyhow!(
                    "control requests must be newline-terminated JSON of at most 64 KiB"
                )),
                Ok(_) => serde_json::from_str::<Request>(&line)
                    .context("invalid meeting control request"),
                Err(error) => Err(error.into()),
            };
            match &request {
                Ok(Request::Stop) => controller.finish(false),
                Ok(Request::Cancel | Request::Shutdown) | Err(_) => controller.finish(true),
                _ => {}
            }
            let terminal = request.is_err();
            if send.send(request).is_err() || terminal {
                break;
            }
        }
    });
    receive
}

pub(crate) fn run(options: Options) -> Result<()> {
    if options.saved_directory.is_none()
        && !options.control
        && options.duration.is_none()
        && !io::stdin().is_terminal()
    {
        bail!(
            "meeting needs a terminal, --duration SECONDS, or --control for unattended start/stop"
        );
    }
    crate::session_events::install_stop_handler(signal)?;
    let mut events = Events {
        json: options.json || options.control,
        sequence: 0,
    };
    let result = run_session(&options, &mut events);
    if let Err(error) = &result {
        let _ = events.send(
            "error",
            None,
            serde_json::json!({"message":format!("{error:#}"),"fatal":true}),
        );
    }
    result
}

fn run_session(options: &Options, events: &mut Events) -> Result<()> {
    let controller = Arc::new(Controller::default());
    let input = options.control.then(|| input(Arc::clone(&controller)));
    events.send(
        "ready",
        None,
        serde_json::json!({"source":"meeting","requires_start":options.control}),
    )?;
    if let Some(input) = &input {
        match input.recv().context("meeting controller disconnected")?? {
            Request::Start => {}
            _ => bail!("meeting control requires start before stop or cancel"),
        }
    }
    let _live_lease = if options.saved_directory.is_none() {
        Some(crate::meeting_store::Lock::profile(
            "capture",
            "meeting capture is already active for this profile",
        )?)
    } else {
        None
    };
    let mut saved_session = options
        .saved_directory
        .as_deref()
        .map(SavedSession::open)
        .transpose()?;
    let directory = if let Some(directory) = &options.saved_directory {
        directory.clone()
    } else {
        std::fs::create_dir_all(&options.output_directory)
            .context("cannot create meetings output directory")?;
        options.output_directory.join(format!(
            "{}-{}",
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_millis(),
            std::process::id()
        ))
    };
    let id = directory
        .file_name()
        .context("meeting directory has no name")?
        .to_string_lossy()
        .into_owned();
    let mut capture = if saved_session.is_some() {
        None
    } else {
        let capture = Capture::start(&directory, options.duration, signalled)?;
        controller.attach(Arc::clone(&capture.stop));
        Some(capture)
    };
    events.send(
        "started",
        Some(&id),
        serde_json::json!({"directory":directory,"tracks":["Microphone","System"]}),
    )?;
    if let Some(session) = &mut saved_session {
        if let Err(error) = session.name_from_calendar(&directory) {
            std::eprintln!("warning: calendar meeting name unavailable: {error:#}");
        }
        events.send(
            "restored",
            Some(&id),
            serde_json::json!({"directory":directory,"manifest":session.manifest}),
        )?;
        eprintln!("transcribing saved meeting {}", directory.display());
    } else {
        eprintln!(
            "saving meeting to {}; {}",
            directory.display(),
            if options.control {
                "send stop to finish; Ctrl-C cancels"
            } else {
                "Ctrl-C finishes; a second interrupt cancels"
            }
        );
    }

    let mut recognition_error = None;
    let mut worker = match Worker::start(
        &options.args,
        &directory,
        saved_session
            .as_ref()
            .map(|session| session.manifest.track_frames),
    ) {
        Ok(worker) => Some(worker),
        Err(error) => {
            recognition_error = Some(format!("cannot start recognition: {error:#}"));
            events.send(
                "recognition_error",
                Some(&id),
                serde_json::json!({"message":recognition_error,"recording_continues":saved_session.is_none()}),
            )?;
            None
        }
    };
    let mut announced = false;
    let mut saved = saved_session.is_some();
    let mut completed = false;
    loop {
        if let Some(capture) = &capture {
            while let Ok(notice) = capture.events.try_recv() {
                let label = if notice["track"] == "microphone" {
                    "Microphone"
                } else {
                    "System"
                };
                let state = notice["state"].as_str().unwrap_or("changed");
                if let Some(reason) = notice["reason"].as_str() {
                    eprintln!("{label}: {state} ({reason})");
                } else {
                    eprintln!("{label}: {state}");
                }
                events.send("source_status", Some(&id), notice)?;
            }
        }
        if !announced && capture.as_ref().is_some_and(Capture::ready) {
            events.send(
                "recording",
                Some(&id),
                serde_json::json!({"directory":directory}),
            )?;
            announced = true;
        }
        if let Some(input) = &input {
            while let Ok(request) = input.try_recv() {
                match request? {
                    Request::Start => bail!(
                        "a meeting is already active; start a new process for the next meeting"
                    ),
                    Request::Stop | Request::Cancel | Request::Shutdown => {}
                }
            }
        }
        if controller.cancelled.load(Ordering::SeqCst) {
            drop(worker);
            drop(capture);
            let _ = std::fs::remove_file(directory.join(".transcript.pending.json"));
            events.send("cancelled", Some(&id), serde_json::json!({"directory":directory,"recoverable":!saved,"audio_stopped":saved}))?;
            return Ok(());
        }
        let mut worker_ended = false;
        if let Some(current) = worker.as_mut() {
            while let Ok(event) = current.events.try_recv() {
                current.pending.fetch_sub(1, Ordering::SeqCst);
                let (mut kind, mut data) = event?;
                if kind == "recognition_error" {
                    data["recording_continues"] = serde_json::json!(!saved);
                    recognition_error = data
                        .get("message")
                        .and_then(serde_json::Value::as_str)
                        .map(str::to_owned);
                    eprintln!(
                        "recognition failed; {}: {}",
                        if saved {
                            "saved meeting audio is retained"
                        } else {
                            "continuing to save meeting audio"
                        },
                        recognition_error.as_deref().unwrap_or("unknown error")
                    );
                }
                if kind == "transcribed" {
                    // Cancellation and final publication share one decision lock.
                    // Once promoted, completion wins any later cancel request.
                    let _decision = controller.stop.lock().unwrap();
                    if controller.cancelled.load(Ordering::SeqCst) {
                        break;
                    }
                    if !saved {
                        bail!("recognition finished before meeting audio was saved");
                    }
                    std::fs::rename(
                        directory.join(".transcript.pending.json"),
                        directory.join("transcript.json"),
                    )?;
                    std::fs::File::open(&directory)?.sync_all()?;
                    kind = "completed".into();
                    completed = true;
                }
                events.send(&kind, Some(&id), data.clone())?;
                if !events.json && matches!(kind.as_str(), "update" | "completed") {
                    if let Some(changes) = data.get("reading_changes").filter(|v| !v.is_null()) {
                        print_reading_changes(changes, completed)?;
                    }
                }
                if completed {
                    break;
                }
            }
            if completed {
                break;
            }
            if let Some(status) = current.child.try_wait()? {
                if current.events_done.load(Ordering::Acquire)
                    && current.pending.load(Ordering::SeqCst) == 0
                {
                    worker_ended = true;
                    if recognition_error.is_none() {
                        let message = format!(
                            "recognition worker exited without completion ({status}){}",
                            crate::diagnostics::diagnostic_tail(Some(&current.diagnostics))
                        );
                        recognition_error = Some(message.clone());
                        events.send(
                            "recognition_error",
                            Some(&id),
                            serde_json::json!({"message":message,"recording_continues":!saved}),
                        )?;
                    }
                }
            }
        }
        if worker_ended {
            worker.take();
        }
        if capture.as_ref().is_some_and(Capture::finished) {
            saved_session = Some(capture.take().unwrap().finish()?);
            if let Err(error) = saved_session
                .as_mut()
                .unwrap()
                .name_from_calendar(&directory)
            {
                std::eprintln!("warning: calendar meeting name unavailable: {error:#}");
            }
            let manifest = &saved_session.as_ref().unwrap().manifest;
            saved = true;
            events.send(
                "saved",
                Some(&id),
                serde_json::json!({"directory":directory,"manifest":manifest}),
            )?;
            if recognition_error.is_none() {
                if let Some(current) = worker.as_mut() {
                    if let Err(error) = current.finish_capture(manifest.track_frames) {
                        recognition_error = Some(format!("cannot finish recognition: {error:#}"));
                        events.send("recognition_error", Some(&id), serde_json::json!({"message":recognition_error,"recording_continues":false}))?;
                        worker.take();
                    }
                }
            }
        }
        if saved && worker.is_none() {
            bail!(
                "meeting audio saved to {}; recognition failed: {}",
                directory.display(),
                recognition_error
                    .as_deref()
                    .unwrap_or("recognition unavailable")
            );
        }
        std::thread::sleep(Duration::from_millis(10));
    }
    if !events.json {
        crate::delivery::write_stdout(
            &mut io::stdout().lock(),
            format_args!("{}\n", directory.join("transcript.json").display()),
        )?;
    }
    Ok(())
}

// The inference service is a child in the existing supervised job group. Keeping
// it out of the controller lets cancel/EOF stop even a blocked native inference.
// This environment entry point is internal; it is not another public command.
pub(crate) const WORKER_ENV: &str = "FSCRIPT_INTERNAL_MEETING_TRANSCRIBE";

#[derive(Deserialize, Serialize)]
struct WorkerConfig {
    directory: PathBuf,
    final_frames: Option<[u64; 2]>,
}

struct Worker {
    child: Child,
    input: Option<ChildStdin>,
    events: mpsc::Receiver<Result<(String, serde_json::Value)>>,
    events_done: Arc<AtomicBool>,
    pending: Arc<std::sync::atomic::AtomicUsize>,
    diagnostics: tempfile::NamedTempFile,
}

impl Worker {
    fn start(args: &CliArgs, directory: &Path, final_frames: Option<[u64; 2]>) -> Result<Self> {
        let mut command = Command::new(std::env::current_exe()?);
        command.arg("meeting-audio").args([
            "--stream",
            "--no-diarization",
            "--device",
            &args.model.device,
        ]);
        if let Some(preset) = args.model.preset {
            command.args(["--model", preset.name]);
        } else {
            command.args(["--model-url", &args.model.url]);
        }
        if !args.model.directory.as_os_str().is_empty() {
            command.arg("--model-dir").arg(&args.model.directory);
        }
        if args.model.preset.is_none() {
            command.arg("--model-package").arg(&args.model.package);
        }
        let diagnostics = tempfile::NamedTempFile::new()?;
        command
            .env(
                WORKER_ENV,
                serde_json::to_string(&WorkerConfig {
                    directory: directory.into(),
                    final_frames,
                })?,
            )
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::from(diagnostics.reopen()?));
        let mut child = command
            .spawn()
            .context("cannot start meeting recognition worker")?;
        let input = child.stdin.take();
        let output = child
            .stdout
            .take()
            .context("missing meeting recognition stdout")?;
        let (send, events) = mpsc::sync_channel(16);
        let events_done = Arc::new(AtomicBool::new(false));
        let done = Arc::clone(&events_done);
        let pending = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let queued = Arc::clone(&pending);
        std::thread::spawn(move || {
            for line in BufReader::new(output).lines() {
                let event = (|| {
                    let value: serde_json::Value = serde_json::from_str(&line?)?;
                    let kind = value
                        .get("type")
                        .and_then(serde_json::Value::as_str)
                        .context("invalid recognition event type")?
                        .to_owned();
                    let data = value
                        .get("data")
                        .context("missing recognition event data")?
                        .clone();
                    Ok((kind, data))
                })();
                queued.fetch_add(1, Ordering::SeqCst);
                if send.send(event).is_err() {
                    break;
                }
            }
            done.store(true, Ordering::Release);
        });
        Ok(Self {
            child,
            input,
            events,
            events_done,
            pending,
            diagnostics,
        })
    }

    fn finish_capture(&mut self, frames: [u64; 2]) -> Result<()> {
        let input = self.input.as_mut().context("recognition stdin closed")?;
        serde_json::to_writer(&mut *input, &frames)?;
        input.write_all(b"\n")?;
        input.flush()?;
        self.input.take();
        Ok(())
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        self.input.take();
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

pub(crate) fn run_worker(raw: Vec<String>) -> Result<()> {
    let config: WorkerConfig = serde_json::from_str(
        &std::env::var(WORKER_ENV).context("missing meeting worker configuration")?,
    )?;
    let directory = config.directory;
    // Descendant model workers must not accidentally enter this service.
    std::env::remove_var(WORKER_ENV);
    let args = crate::cli::parse_args_with_default_model(&raw, || Ok(None))?;
    let options = Options {
        args,
        control: false,
        json: true,
        duration: None,
        output_directory: directory.clone(),
        saved_directory: None,
    };
    let mut events = Events {
        json: true,
        sequence: 0,
    };
    let result = transcribe_meeting(&options, &directory, &mut events, config.final_frames);
    if let Err(error) = &result {
        let _ = events.send(
            "recognition_error",
            None,
            serde_json::json!({"message":format!("{error:#}"),"recording_continues":true}),
        );
    }
    result
}

fn transcribe_meeting(
    options: &Options,
    directory: &Path,
    events: &mut Events,
    mut final_frames: Option<[u64; 2]>,
) -> Result<()> {
    let (send, finish) = mpsc::sync_channel(1);
    if final_frames.is_none() {
        std::thread::spawn(move || {
            let mut line = String::new();
            let result = (|| {
                let length = io::stdin().lock().take(1025).read_line(&mut line)?;
                if length == 0 || length > 1024 || !line.ends_with('\n') {
                    bail!("meeting capture control closed before finish");
                }
                Ok(serde_json::from_str::<[u64; 2]>(&line)?)
            })();
            let _ = send.send(result);
        });
    }
    let mut speakers = match speakers::Speakers::start() {
        Ok(worker) => worker,
        Err(error) => {
            speaker_failure(events, &error)?;
            None
        }
    };
    let mut loaded = crate::engine::load_meeting_engine(&options.args.model)?;
    events.send(
        "model_ready",
        None,
        serde_json::json!({"model":loaded.metadata,"load_seconds":loaded.load_seconds}),
    )?;
    let mut tracks = [
        LiveTrack::new(Track::Microphone)?,
        LiveTrack::new(Track::System)?,
    ];
    if final_frames.is_none() && std::env::var("FSCRIPT_FAST_DRAFT").as_deref() == Ok("1") {
        for track in &mut tracks {
            track.schedule.fast_draft = true;
        }
    }
    let mut publication = Publication::default();
    // Saved audio is all available at once; live audio arrives in real time.
    let replay = final_frames;
    loop {
        let mut progress = false;
        for index in 0..2 {
            if let Ok(frames) = finish.try_recv() {
                final_frames = Some(frames?);
            }
            let available = if let Some(frames) = final_frames {
                frames[index]
            } else {
                std::fs::metadata(directory.join(if index == 0 {
                    "microphone.pcm"
                } else {
                    "system.pcm"
                }))?
                .len()
                    / 2
            };
            let confirmed = replay
                .and(speakers.as_ref())
                .and_then(|worker| replay_limit(worker, tracks[index].track));
            let available = confirmed.map_or(available, |limit| {
                available
                    .min(limit)
                    .min(tracks[index].position + REPLAY_STEP)
            });
            if tracks[index].position < available {
                progress = true;
            }
            tracks[index].feed(directory, available)?;
            // Confirmed saved audio needs no intermediate drafts.
            tracks[index].schedule.skip_draft = confirmed.is_some();
            while confirmed.is_some() && tracks[index].position < available {
                tracks[index].feed(directory, available)?;
            }
        }
        let at_end = final_frames.is_some_and(|frames| {
            tracks
                .iter()
                .zip(frames)
                .all(|(track, end)| track.position >= end)
        });
        let mut speaker_changed = None;
        if let Some(worker) = speakers.as_mut() {
            // Saved audio is complete, so detection never waits for recognition.
            let (positions, ended) = match replay {
                Some(frames) => (frames, true),
                None => ([tracks[0].position, tracks[1].position], at_end),
            };
            match worker.advance(directory, positions, ended) {
                Ok(changed) => {
                    speaker_changed = changed;
                }
                Err(error) => {
                    speakers.take();
                    speaker_failure(events, &error)?;
                }
            }
        }
        let finalized = at_end && speakers.as_ref().is_none_or(|worker| worker.complete());
        let mut changed = false;
        for track in &mut tracks {
            changed |= track.advance(
                directory,
                &mut loaded,
                speakers
                    .as_ref()
                    .map_or(&[], |worker| worker.turns(track.track)),
                speakers.as_ref().map(|worker| worker.confirmation()),
                finalized,
            )?;
            if let Some(affected) = &speaker_changed {
                if let Some(worker) = speakers.as_ref() {
                    changed |= track.schedule.relabel(
                        track.position,
                        worker.turns(track.track),
                        affected.clone(),
                    )?;
                }
            }
        }
        if changed && !finalized {
            publish(
                options,
                events,
                directory,
                &mut tracks,
                &loaded,
                &speakers,
                &mut publication,
            )?;
        }
        if let Some(frames) = final_frames {
            if tracks
                .iter()
                .zip(frames)
                .all(|(track, end)| track.position >= end)
            {
                if speakers.as_ref().is_some_and(|worker| !worker.complete()) {
                    std::thread::sleep(Duration::from_millis(10));
                    continue;
                }
                let (_, final_changes) =
                    update_canonical(&mut tracks, &mut publication, options.args.clean_output)?;
                let projection = publication.reading.as_ref().unwrap().projection();
                let mut result = snapshot(options, directory, &tracks, &loaded, true, &projection)?;
                if let Some(worker) = speakers.as_ref() {
                    worker.metadata(&mut result);
                }
                save(directory, &result, false)?;
                events.send("transcribed", None, serde_json::json!({"directory":directory,"output_path":directory.join("transcript.json"),"result":result,"reading_changes":final_changes}))?;
                return Ok(());
            }
        }
        if !progress {
            std::thread::sleep(Duration::from_millis(10));
        }
    }
}

/// Saved audio is recognized in steps, each followed by an update and, when due,
/// a checkpoint.
const REPLAY_STEP: u64 = 30 * crate::SAMPLE_RATE as u64;

/// How far saved audio may be recognized while speakers are still detected.
/// The microphone is one local voice, so its windows never depend on detection
/// and are ready when it ends. Remote windows follow speaker boundaries, which
/// are refined last: recognizing them earlier would lose or misplace labels.
/// `None` lifts the limit when detection stalls, as it must not hold back speech.
fn replay_limit(worker: &speakers::Speakers, track: Track) -> Option<u64> {
    if worker.complete() {
        return Some(u64::MAX);
    }
    let (confirmed, stalled) = worker.confirmation();
    if stalled || !worker.separates_microphone() {
        return None;
    }
    Some(match track {
        Track::Microphone => confirmed - confirmed % REPLAY_STEP,
        Track::System => 0,
    })
}

struct LiveTrack {
    track: Track,
    position: u64,
    schedule: schedule::Schedule,
}

impl LiveTrack {
    fn new(track: Track) -> Result<Self> {
        match std::env::var("FSCRIPT_MEETING_PIPELINE").as_deref() {
            Err(std::env::VarError::NotPresent) | Ok("canonical") => {},
            Ok("legacy") => bail!("the legacy meeting pipeline was removed; use a preserved baseline binary for comparisons"),
            _ => bail!("FSCRIPT_MEETING_PIPELINE must be canonical when set"),
        }
        Ok(Self {
            track,
            position: 0,
            schedule: schedule::Schedule::new(track),
        })
    }

    // A slow cold start can leave several seconds on disk. In the experimental
    // live path read that backlog in one bounded pass, avoiding obsolete drafts.
    // Saved replays retain the established 100ms cadence.
    // Recognition reads its own actual input interval from durable PCM.
    fn feed(&mut self, directory: &Path, available: u64) -> Result<()> {
        let limit = if self.schedule.fast_draft {
            schedule::WINDOW
        } else {
            crate::SAMPLE_RATE as u64 / 10
        };
        let count = available.saturating_sub(self.position).min(limit) as usize;
        if count == 0 {
            return Ok(());
        }
        let samples =
            crate::meeting_store::read_frames(directory, self.track, self.position, count)?;
        if samples.len() != count {
            bail!(
                "meeting audio was truncated during transcription; saved files were not replaced"
            );
        }
        self.position += samples.len() as u64;
        Ok(())
    }

    fn advance(
        &mut self,
        directory: &Path,
        engine: &mut LoadedEngine,
        turns: &[attribution::Turn],
        speaker_progress: Option<(u64, bool)>,
        finished: bool,
    ) -> Result<bool> {
        let schedule = &mut self.schedule;
        // Optional identity detection cannot hold back speech indefinitely. Its
        // stale partial turns would create false boundaries, so use unknown
        // identity while the same source schedule catches up from durable PCM.
        let stale = !finished
            && speaker_progress.is_some_and(|(cursor, stalled)| {
                stalled && self.position.saturating_sub(cursor) > schedule::WINDOW
            });
        let turns = if stale { &[][..] } else { turns };
        let stable = if finished {
            self.position
        } else if stale {
            self.position.saturating_sub(schedule::LABEL_CONTEXT)
        } else {
            speaker_progress
                .map(|(cursor, _)| cursor)
                .unwrap_or(self.position)
                .min(self.position)
                .saturating_sub(schedule::LABEL_CONTEXT)
        };
        schedule.advance(self.position, stable, turns, finished, |start, end| {
            let audio = crate::meeting_store::read_frames(
                directory,
                self.track,
                start,
                (end - start) as usize,
            )?;
            if audio.len() as u64 != end - start {
                bail!("recognition audio was truncated")
            }
            if audio.iter().all(|sample| *sample == 0) {
                return Ok(schedule::Recognition::Silence);
            }
            let samples: Vec<_> = audio
                .into_iter()
                .map(|v| v as f32 / i16::MAX as f32)
                .collect();
            let mut outcome = InferenceOutcome::default();
            outcome.decode_chunk(engine.engine.as_mut(), &samples, start as usize, true)?;
            Ok(schedule::Recognition::Decoded(outcome))
        })
    }
}

fn snapshot(
    options: &Options,
    directory: &Path,
    tracks: &[LiveTrack; 2],
    loaded: &LoadedEngine,
    finalized: bool,
    projection: &crate::transcript::timeline::Projection,
) -> Result<BenchmarkResult> {
    let mut outcome = InferenceOutcome::default();
    for track in tracks {
        outcome.transcribe_seconds += track.schedule.seconds;
        outcome.chunks.extend(track.schedule.chunks.iter().cloned());
    }
    outcome
        .chunks
        .sort_by(|a, b| a.start_s.total_cmp(&b.start_s));
    for (index, chunk) in outcome.chunks.iter_mut().enumerate() {
        chunk.index = index;
    }
    let mut result = crate::transcribe::finalize_transcription(
        &options.args,
        "meeting",
        directory,
        "local-meeting-channels",
        PreparedAudio {
            wav_path: directory.into(),
            source_start_s: 0.0,
            // This legacy field specifically reports FFmpeg use. Meeting PCM
            // is normalized by the shared Rust resampler.
            normalized: false,
            _tempdir: None,
        },
        crate::transcribe::CompletedInference {
            outcome,
            load_seconds: loaded.load_seconds,
            directory: loaded.directory.clone(),
            metadata: loaded.metadata.clone(),
            audio_seconds: tracks.iter().map(|track| track.position).max().unwrap_or(0) as f64
                / crate::SAMPLE_RATE as f64,
        },
    )?;
    if finalized {
        result.meeting = Some(crate::meeting_store::inspect(directory)?);
    }
    let revision = tracks.iter().try_fold(0u64, |total, track| {
        total
            .checked_add(track.schedule.revision)
            .context("transcript timeline revision overflow")
    })?;
    result.timeline = Some(crate::transcript::timeline::Snapshot::new(
        revision,
        [tracks[0].position, tracks[1].position],
        tracks
            .iter()
            .flat_map(|t| t.schedule.records().cloned())
            .collect(),
        options.args.clean_output,
    )?);
    result.text.clone_from(&projection.text);
    result.segments = (!projection.channels.is_empty()).then(|| projection.channels.clone());
    result.conversation = Some(projection.conversation.clone());
    if options.args.clean_output {
        for chunk in &mut result.chunks {
            chunk.text = crate::output::clean_pathological_repeated_words(&chunk.text);
        }
    }
    result.chunk_seconds = Some(schedule::WINDOW as f64 / crate::SAMPLE_RATE as f64);
    result.chunk_overlap_seconds = schedule::CONTEXT as f64 / crate::SAMPLE_RATE as f64;
    result.preview_transcribe_seconds = Some(0.);
    Ok(result)
}

fn save(directory: &Path, result: &BenchmarkResult, partial: bool) -> Result<()> {
    crate::delivery::write_output_file(
        &serde_json::to_string_pretty(result)?,
        &directory.join(if partial {
            "transcript.partial.json"
        } else {
            ".transcript.pending.json"
        }),
    )?;
    Ok(())
}

#[derive(Default)]
struct Publication {
    checkpoint: Option<(Instant, u64)>,
    revision: u64,
    reading: Option<crate::transcript::live::LiveView>,
}

fn update_canonical(
    tracks: &mut [LiveTrack; 2],
    publication: &mut Publication,
    clean_output: bool,
) -> Result<(
    crate::transcript::timeline::ChangeSet,
    crate::transcript::changes::ReadingChanges,
)> {
    let mut upsert = Vec::new();
    let mut remove = Vec::new();
    let mut revision = 0u64;
    for track in tracks.iter_mut() {
        let schedule = &mut track.schedule;
        revision = revision
            .checked_add(schedule.revision)
            .context("transcript timeline revision overflow")?;
        let (changed, removed) = schedule.take_changes();
        upsert.extend(changed);
        remove.extend(removed);
    }
    let changes = crate::transcript::timeline::ChangeSet {
        version: 1,
        base_revision: publication.revision,
        revision,
        clean_output,
        source_frames: crate::transcript::timeline::SourceFrames::new([
            tracks[0].position,
            tracks[1].position,
        ]),
        upsert,
        remove,
    };
    let reading = publication
        .reading
        .get_or_insert_with(|| crate::transcript::live::LiveView::new(clean_output));
    let edits = reading.update(&changes)?;
    publication.revision = revision;
    Ok((changes, edits))
}

fn publish(
    options: &Options,
    events: &mut Events,
    directory: &Path,
    tracks: &mut [LiveTrack; 2],
    loaded: &LoadedEngine,
    speakers: &Option<speakers::Speakers>,
    publication: &mut Publication,
) -> Result<()> {
    let (changes, reading_changes) =
        update_canonical(tracks, publication, options.args.clean_output)?;
    if publication
        .checkpoint
        .is_none_or(|(saved, _)| saved.elapsed() >= Duration::from_secs(5))
    {
        let projection = publication.reading.as_ref().unwrap().projection();
        let mut result = snapshot(options, directory, tracks, loaded, false, &projection)?;
        if let Some(worker) = speakers.as_ref() {
            worker.metadata(&mut result);
        }
        save(directory, &result, true)?;
        publication.checkpoint = Some((Instant::now(), changes.revision));
    }
    events.send(
        "update",
        None,
        serde_json::json!({
            "provisional": true,
            "committed_through_s": tracks[0].schedule.committed_seconds()
                .min(tracks[1].schedule.committed_seconds()),
            "timeline_changes": changes,
            "reading_changes": reading_changes,
            "checkpoint_revision": publication.checkpoint.map(|(_, revision)| revision),
            "output_path": directory.join("transcript.partial.json")
        }),
    )
}

pub(crate) fn print_reading_changes(value: &serde_json::Value, finalized: bool) -> Result<()> {
    let edits: crate::transcript::changes::ReadingChanges = serde_json::from_value(value.clone())?;
    let label = if finalized {
        "final"
    } else if edits.paragraphs.delete > 0 {
        "revised"
    } else {
        "live"
    };
    for line in crate::output::render_speaker_lines(
        &edits.paragraphs.insert,
        crate::types::SpeakersFormat::Timestamped,
        false,
    ) {
        eprintln!("[{label}] {line}");
    }
    if edits.paragraphs.delete > 0 && edits.paragraphs.insert.is_empty() {
        eprintln!("[{label}] Earlier provisional text removed.");
    }
    Ok(())
}

fn speaker_failure(events: &mut Events, error: &anyhow::Error) -> Result<()> {
    eprintln!("speaker labels unavailable; transcription continues: {error:#}");
    events.send("speaker_status", None, serde_json::json!({"state":"unavailable","message":format!("Speaker labels unavailable; transcription continues: {error:#}")}))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::SpeechEngine;
    use crate::types::ModelMetadata;
    use transcribe_rs::{TranscriptionResult, TranscriptionSegment};

    struct DigestEngine;
    impl SpeechEngine for DigestEngine {
        fn transcribe(&mut self, samples: &[f32]) -> Result<TranscriptionResult> {
            assert!(samples.len() as u64 <= schedule::WINDOW + schedule::CONTEXT);
            let hash = samples
                .iter()
                .fold(14695981039346656037u64, |hash, sample| {
                    (hash ^ sample.to_bits() as u64).wrapping_mul(1099511628211)
                });
            let text = format!("{hash:x}");
            Ok(TranscriptionResult {
                text: text.clone(),
                segments: Some(vec![TranscriptionSegment {
                    start: 0.0,
                    end: samples.len() as f32 / crate::SAMPLE_RATE as f32,
                    text,
                }]),
            })
        }
    }

    fn engine() -> LoadedEngine {
        LoadedEngine {
            engine: Box::new(DigestEngine),
            load_seconds: 0.25,
            directory: "fixture".into(),
            metadata: ModelMetadata {
                name: "fixture".into(),
                source_url: "fixture".into(),
                runtime: "test".into(),
                device: "cpu".into(),
                revision: None,
                artifact_sha256: None,
            },
        }
    }

    #[test]
    fn live_backlog_avoids_stale_drafts_and_keeps_original_samples() {
        let root = tempfile::tempdir().unwrap();
        let directory = root.path().join("session");
        let mut writer = crate::meeting_store::Writer::create(&directory).unwrap();
        let count = 3 * crate::SAMPLE_RATE;
        writer
            .append(Track::Microphone, 0, &vec![7; count])
            .unwrap();
        writer.finish().unwrap();
        let mut track = LiveTrack::new(Track::Microphone).unwrap();
        track.schedule.fast_draft = true;
        track.feed(&directory, count as u64).unwrap();
        assert_eq!(track.position, count as u64);
        let mut loaded = engine();
        track
            .advance(&directory, &mut loaded, &[], None, false)
            .unwrap();
        track
            .advance(&directory, &mut loaded, &[], None, true)
            .unwrap();
        let records: Vec<_> = track.schedule.records().collect();
        assert_eq!(records.len(), 1);
        assert_eq!(records[0].input_start_frame, 0);
        assert_eq!(records[0].core_end_frame, count as u64);
    }

    #[test]
    fn property_source_records_match_independent_pcm_inference_across_arrival_and_stop() {
        for (seed, length) in [
            0,
            1600,
            8 * crate::SAMPLE_RATE,
            8 * crate::SAMPLE_RATE + 1,
            15 * crate::SAMPLE_RATE,
            26 * crate::SAMPLE_RATE + 123,
        ]
        .into_iter()
        .enumerate()
        {
            let root = tempfile::tempdir().unwrap();
            let directory = root.path().join("meeting");
            let mut writer = crate::meeting_store::Writer::create(&directory).unwrap();
            let mut random = seed as u64 + 1;
            let samples: Vec<i16> = (0..length)
                .map(|_| {
                    random = random.wrapping_mul(6364136223846793005).wrapping_add(1);
                    random as i16
                })
                .collect();
            writer.append(Track::Microphone, 0, &samples).unwrap();
            writer.finish().unwrap();
            let mut track = LiveTrack::new(Track::Microphone).unwrap();
            let mut loaded = engine();
            while track.position < length as u64 {
                random = random.wrapping_mul(6364136223846793005).wrapping_add(1);
                let available = (track.position + random % 17000 + 1).min(length as u64);
                track.feed(&directory, available).unwrap();
                track
                    .advance(&directory, &mut loaded, &[], None, false)
                    .unwrap();
            }
            track
                .advance(&directory, &mut loaded, &[], None, true)
                .unwrap();
            assert_eq!(track.position, length as u64);
            for record in track.schedule.records() {
                assert_eq!(
                    record.state,
                    crate::transcript::timeline::RecordState::Committed
                );
                let input: Vec<_> = samples
                    [record.input_start_frame as usize..record.core_end_frame as usize]
                    .iter()
                    .map(|v| *v as f32 / i16::MAX as f32)
                    .collect();
                let expected = DigestEngine.transcribe(&input).unwrap();
                assert_eq!(record.cues.len(), 1);
                assert_eq!(record.cues[0].text, expected.text);
            }
        }
    }

    #[test]
    fn final_metadata_counts_the_single_schedule_and_keeps_older_documents_readable() {
        let root = tempfile::tempdir().unwrap();
        let directory = root.path().join("meeting");
        let mut writer = crate::meeting_store::Writer::create(&directory).unwrap();
        writer
            .append(Track::Microphone, 0, &vec![123; 3 * crate::SAMPLE_RATE])
            .unwrap();
        writer.finish().unwrap();
        let mut tracks = [
            LiveTrack::new(Track::Microphone).unwrap(),
            LiveTrack::new(Track::System).unwrap(),
        ];
        let mut loaded = engine();
        while tracks[0].position < 3 * crate::SAMPLE_RATE as u64 {
            tracks[0]
                .feed(&directory, 3 * crate::SAMPLE_RATE as u64)
                .unwrap();
            tracks[0]
                .advance(&directory, &mut loaded, &[], None, false)
                .unwrap();
        }
        for track in &mut tracks {
            track
                .advance(&directory, &mut loaded, &[], None, true)
                .unwrap();
        }
        let options = Options {
            args: crate::cli::parse_args_with_default_model(
                &[
                    "meeting".into(),
                    "--stream".into(),
                    "--no-diarization".into(),
                ],
                || Ok(None),
            )
            .unwrap(),
            control: false,
            json: true,
            duration: None,
            output_directory: root.path().into(),
            saved_directory: None,
        };
        let mut publication = Publication::default();
        update_canonical(&mut tracks, &mut publication, options.args.clean_output).unwrap();
        let projection = publication.reading.as_ref().unwrap().projection();
        let result = snapshot(&options, &directory, &tracks, &loaded, true, &projection).unwrap();
        assert_eq!(result.preview_transcribe_seconds, Some(0.));
        assert_eq!(result.chunk_seconds, Some(8.));
        assert_eq!(result.chunk_overlap_seconds, 0.5);
        let measured: f64 = result.chunks.iter().map(|c| c.transcribe_seconds).sum();
        assert!((result.transcribe_seconds - measured).abs() < 1e-9);
        assert!((result.total_inside_seconds - result.load_seconds - measured).abs() < 1e-9);
        let mut older = serde_json::to_value(&result).unwrap();
        for field in ["timeline", "conversation", "preview_transcribe_seconds"] {
            older.as_object_mut().unwrap().remove(field);
        }
        let decoded: BenchmarkResult = serde_json::from_value(older).unwrap();
        assert!(decoded.timeline.is_none());
        assert!(decoded.preview_transcribe_seconds.is_none());
    }
}
