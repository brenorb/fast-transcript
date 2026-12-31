//! Durable local file queue. Only a finished transcript marks a job complete.
use anyhow::{bail, ensure, Context, Result};
use clap::{Arg, ArgMatches, Command};
use serde::{Deserialize, Serialize};
use std::{
    fs::{self, File},
    path::{Path, PathBuf},
};

pub(crate) fn command() -> Command {
    let job = |name: &'static str, help: &'static str| {
        Command::new(name)
            .about(help)
            .arg(Arg::new("id").required(true))
    };
    Command::new("batch")
        .about("Queue local files and folders or show saved progress")
        .arg(
            Arg::new("root")
                .long("root")
                .help("Desktop library directory"),
        )
        .subcommand(
            Command::new("add")
                .about("Queue media, including nested folders")
                .arg(Arg::new("paths").num_args(1..).required(true)),
        )
        .subcommand(
            Command::new("run").about("Resume and process queued files with one loaded model"),
        )
        .subcommand(Command::new("pause").about("Stop after the current file"))
        .subcommand(job("first", "Process this job next"))
        .subcommand(job("retry", "Queue a failed job again"))
        .subcommand(job(
            "remove",
            "Forget a queue entry, keeping source files and saved transcripts",
        ))
}
#[derive(Default, Serialize, Deserialize)]
struct Queue {
    paused: bool,
    active: Option<String>,
    items: Vec<Job>,
}
#[derive(Serialize, Deserialize)]
struct Job {
    id: String,
    path: PathBuf,
    error: Option<String>,
    completed: bool,
}

fn collect(path: &Path, paths: &mut Vec<PathBuf>, depth: usize) -> Result<()> {
    ensure!(depth < 64, "folder nesting is too deep");
    let meta = path
        .symlink_metadata()
        .with_context(|| format!("cannot open {}", path.display()))?;
    if meta.is_dir() {
        let mut children = fs::read_dir(path)?.collect::<std::io::Result<Vec<_>>>()?;
        children.sort_by_key(|e| e.file_name());
        for e in children {
            if !e.file_name().to_string_lossy().starts_with('.') {
                collect(&e.path(), paths, depth + 1)?;
            }
        }
    } else if meta.is_file() {
        let ext = path
            .extension()
            .and_then(|v| v.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();
        if depth == 0
            || matches!(
                ext.as_str(),
                "wav"
                    | "aif"
                    | "aiff"
                    | "mp3"
                    | "mp4"
                    | "aac"
                    | "m4a"
                    | "m4v"
                    | "mov"
                    | "flac"
                    | "webm"
                    | "ogg"
                    | "opus"
                    | "mkv"
                    | "caf"
                    | "wma"
                    | "avi"
            )
        {
            ensure!(path.to_str().is_some(), "file path must be UTF-8");
            paths.push(path.canonicalize()?);
        }
    }
    Ok(())
}
fn lock(root: &Path, name: &str) -> Result<File> {
    Ok(File::options()
        .create(true)
        .truncate(false)
        .write(true)
        .open(root.join(name))?)
}
fn open(root: &Path) -> Result<(File, Queue)> {
    let guard = lock(root, ".batch.lock")?;
    guard.lock()?;
    let path = root.join(".batch.json");
    let mut q: Queue = if path.try_exists()? {
        serde_json::from_slice(&fs::read(path)?)?
    } else {
        Queue::default()
    };
    for job in &mut q.items {
        ensure!(
            job.id.starts_with("batch-")
                && job
                    .id
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || c == b'-'),
            "invalid job identifier"
        );
        let dir = root.join(&job.id);
        ensure!(!dir.is_symlink(), "expected a local job folder");
        if super::file(&dir.join("transcript.json")) {
            job.completed = true;
            job.error = None
        }
    }
    Ok((guard, q))
}
fn save(root: &Path, q: &Queue) -> Result<()> {
    let mut temp = tempfile::NamedTempFile::new_in(root)?;
    serde_json::to_writer_pretty(&mut temp, q)?;
    temp.as_file().sync_all()?;
    temp.persist(root.join(".batch.json"))?;
    Ok(())
}
fn produce(
    input: &Path,
    dir: &Path,
    loaded: &mut Option<crate::engine::LoadedEngine>,
) -> Result<()> {
    ensure!(
        input.is_absolute() && input.symlink_metadata()?.is_file(),
        "source is no longer a regular file"
    );
    ensure!(dir.symlink_metadata()?.is_dir(), "job folder is missing");
    let source = input.to_str().context("invalid source path")?;
    let args = crate::cli::parse_args_with_default_model(
        &["--no-diarization".into(), "--".into(), source.into()],
        crate::settings::default_model_selection,
    )?;
    let prepared = crate::audio::prepare_audio(input, args.media_range)?;
    let result = crate::transcribe::transcribe_reusing(
        &args,
        source,
        input,
        "local-audio-local-model",
        prepared,
        loaded,
    )?;
    let data = crate::output::render_output(&result, crate::types::OutputFormat::Json, false)?;
    let mut pending = tempfile::NamedTempFile::new_in(dir)?;
    std::io::Write::write_all(&mut pending, data.as_bytes())?;
    pending.as_file().sync_all()?;
    pending.persist_noclobber(dir.join("transcript.json"))?;
    Ok(())
}
fn drain(root: &Path) -> Result<()> {
    let owner = lock(root, ".batch-worker.lock")?;
    owner.try_lock().context("another batch is running")?;
    let mut loaded = None;
    let mut first = true;
    loop {
        let (guard, mut q) = open(root)?;
        if first {
            q.paused = false;
            first = false;
        }
        q.active = None;
        let next = q
            .items
            .iter()
            .find(|j| !j.completed && j.error.is_none() && !q.paused);
        let Some(item) = next else {
            save(root, &q)?;
            return Ok(());
        };
        let id = item.id.clone();
        let path = item.path.clone();
        q.active = Some(id.clone());
        save(root, &q)?;
        drop(guard);
        let result = produce(&path, &root.join(&id), &mut loaded);
        let (_guard, mut q) = open(root)?;
        if let Err(error) = result {
            loaded = None;
            if let Some(job) = q.items.iter_mut().find(|j| j.id == id) {
                job.error = Some(format!("{error:#}").chars().take(500).collect());
            }
        }
        q.active = None;
        save(root, &q)?;
    }
}
pub(crate) fn run(m: &ArgMatches, json: bool) -> Result<String> {
    let root = match m.get_one::<String>("root") {
        Some(s) => std::path::absolute(s)?,
        None => super::root()?,
    };
    fs::create_dir_all(&root)?;
    let mut paths = vec![];
    if let Some(("add", args)) = m.subcommand() {
        for p in args.get_many::<String>("paths").unwrap() {
            collect(Path::new(p), &mut paths, 0)?
        }
        ensure!(!paths.is_empty(), "no local media found in the selection");
    }
    if m.subcommand_name() == Some("run") {
        drain(&root)?
    }
    let (_guard, mut q) = open(&root)?;
    let worker = lock(&root, ".batch-worker.lock")?;
    if worker.try_lock().is_ok() {
        q.active = None
    }
    match m.subcommand() {
        Some(("add", _)) => {
            for path in paths {
                if q.items.iter().any(|j| j.path == path && !j.completed) {
                    continue;
                }
                let dir = tempfile::Builder::new()
                    .prefix("batch-")
                    .tempdir_in(&root)?
                    .keep();
                let id = dir.file_name().unwrap().to_string_lossy().into_owned();
                q.items.push(Job {
                    id,
                    path,
                    error: None,
                    completed: false,
                });
            }
        }
        Some(("pause", _)) => q.paused = true,
        Some(("run", _)) | None => {}
        Some((action, args)) => {
            let id = args.get_one::<String>("id").unwrap();
            ensure!(q.active.as_ref() != Some(id), "this job is running");
            let i = q
                .items
                .iter()
                .position(|j| &j.id == id)
                .context("unknown job")?;
            match action {
                "remove" => {
                    q.items.remove(i);
                }
                "retry" => {
                    ensure!(
                        q.items[i].error.take().is_some(),
                        "only failed jobs can be retried"
                    );
                }
                "first" => {
                    ensure!(
                        !q.items[i].completed && q.items[i].error.is_none(),
                        "choose a waiting job"
                    );
                    let j = q.items.remove(i);
                    q.items.insert(0, j);
                }
                _ => bail!("unknown batch action"),
            }
        }
    }
    if m.subcommand_name().is_some() {
        save(&root, &q)?
    }
    if json {
        return Ok(serde_json::to_string(&q)? + "\n");
    }
    let mut out = if q.paused {
        "Paused after current file\n".to_owned()
    } else {
        String::new()
    };
    for j in q.items {
        let state = if j.completed {
            "saved"
        } else if q.active.as_ref() == Some(&j.id) {
            "running"
        } else {
            j.error.as_deref().unwrap_or("waiting")
        };
        out.push_str(&format!("{}\t{}\t{}\n", j.id, state, j.path.display()))
    }
    Ok(out)
}
