//! Local desktop documents. No subprocess, model, or network access.
pub(crate) mod batch;
pub(crate) mod memory;
pub(crate) mod storage;
use crate::types::{BenchmarkResult, Conversation, TranscriptSegment};
use anyhow::{ensure, Context, Result};
use clap::{Arg, ArgAction, ArgMatches, Command};
use serde::Serialize;
use std::{
    fs,
    io::Write,
    path::{Path, PathBuf},
    time::UNIX_EPOCH,
};

pub(crate) fn library_command() -> Command {
    Command::new("library")
        .about("List or search saved desktop transcripts and notes")
        .arg(
            Arg::new("older-than-days")
                .long("older-than-days")
                .value_parser(clap::value_parser!(u32))
                .help("Show only items older than this many days"),
        )
        .arg(Arg::new("query").help("Literal, case-insensitive phrase"))
        .arg(
            Arg::new("root")
                .long("root")
                .help("Desktop data directory containing imports and meetings/"),
        )
        .arg(
            Arg::new("meetings")
                .long("meetings")
                .action(ArgAction::SetTrue)
                .help("Include only meeting sessions"),
        )
        .arg(
            Arg::new("latest")
                .long("latest")
                .action(ArgAction::SetTrue)
                .help("Most recent completed meeting with speech"),
        )
}
pub(crate) fn review_command() -> Command {
    Command::new("review")
        .about("Inspect timed speech or save a corrected copy without changing the original")
        .arg(Arg::new("document").required(true))
        .arg(
            Arg::new("expect")
                .long("expect")
                .requires("cue")
                .help("Require this document revision when editing"),
        )
        .arg(
            Arg::new("cue")
                .long("cue")
                .value_parser(clap::value_parser!(usize))
                .help("One-based passage number"),
        )
        .arg(
            Arg::new("text-file")
                .long("text-file")
                .requires("cue")
                .help("UTF-8 correction or - for stdin"),
        )
        .arg(
            Arg::new("speaker")
                .long("speaker")
                .requires("cue")
                .help("New speaker label"),
        )
        .arg(
            Arg::new("all")
                .long("all")
                .requires("speaker")
                .action(ArgAction::SetTrue)
                .help("Rename every occurrence of the selected speaker"),
        )
        .arg(
            Arg::new("paragraph")
                .long("paragraph")
                .requires("cue")
                .action(ArgAction::SetTrue)
                .help("Start a paragraph here"),
        )
        .arg(
            Arg::new("split")
                .long("split")
                .requires("cue")
                .conflicts_with_all(["text-file", "speaker", "paragraph"])
                .action(ArgAction::SetTrue)
                .help("Save two transcript parts before this passage"),
        )
}
fn root() -> Result<PathBuf> {
    if let Some(dir) = std::env::var_os("FSCRIPT_APP_DATA_DIR") {
        return Ok(dir.into());
    }
    Ok(directories::BaseDirs::new()
        .context("no user data directory")?
        .data_dir()
        .join("fast-transcript/desktop"))
}
fn file(path: &Path) -> bool {
    path.symlink_metadata().is_ok_and(|m| m.is_file())
}
fn children(dir: &Path) -> Result<Vec<PathBuf>> {
    let mut dirs = vec![];
    if !dir.try_exists()? {
        return Ok(dirs);
    }
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        if entry.file_type()?.is_dir() && !entry.file_name().to_string_lossy().starts_with('.') {
            dirs.push(entry.path());
        }
    }
    Ok(dirs)
}
fn read(path: &Path) -> Result<BenchmarkResult> {
    ensure!(file(path), "expected a regular transcript file");
    decode(&fs::read(path)?)
}
fn decode(bytes: &[u8]) -> Result<BenchmarkResult> {
    let mut doc: BenchmarkResult = serde_json::from_slice(bytes)?;
    if doc.transcript_source != "reviewed"
        && !crate::transcript::timeline::refresh_result(&mut doc)?
    {
        crate::output::conversation::prepare(&mut doc)
    }
    Ok(doc)
}
fn cues(doc: &BenchmarkResult) -> &[TranscriptSegment] {
    doc.conversation
        .as_ref()
        .map(|v| v.segments.as_slice())
        .or(doc.segments.as_deref())
        .unwrap_or_default()
}
#[derive(Serialize)]
struct Item {
    title: String,
    path: PathBuf,
    meeting: bool,
    modified: u64,
    bytes: u64,
    audio_bytes: u64,
    archive: Option<PathBuf>,
    preview: String,
    seconds: Option<f64>,
    notes: bool,
    has_text: bool,
    stopped: bool,
}
#[derive(Default, Serialize)]
struct Catalog {
    items: Vec<Item>,
    unreadable: Vec<PathBuf>,
}
fn load(dir: &Path, meeting: bool, query: &str) -> Result<Option<Item>> {
    let mut bytes = 0;
    let mut audio_bytes = 0;
    for e in fs::read_dir(dir)? {
        let e = e?;
        if e.file_type()?.is_file() {
            let len = e.metadata()?.len();
            bytes += len;
            if matches!(
                e.file_name().to_str(),
                Some("system.pcm" | "microphone.pcm")
            ) {
                audio_bytes += len;
            }
        }
    }
    let original = dir.join("transcript.json");
    let manifest = dir.join("meeting.json");
    let reviewed = dir.join("reviewed.json");
    let path = if file(&reviewed) { reviewed } else { original };
    let session = if meeting && file(&manifest) {
        Some(serde_json::from_slice::<serde_json::Value>(&fs::read(
            &manifest,
        )?)?)
    } else {
        None
    };
    if !file(&path) && session.is_none() {
        return Ok(None);
    }
    let doc = if file(&path) {
        Some(read(&path)?)
    } else {
        None
    };
    let stamp = session
        .as_ref()
        .and_then(|m| m["started_at_unix_ms"].as_u64())
        .unwrap_or_else(|| {
            path.metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|d| d.duration_since(UNIX_EPOCH).ok())
                .map_or(0, |d| d.as_millis() as u64)
        });
    let stopped = session.as_ref().is_some_and(|m| m["state"] == "stopped")
        && !doc
            .as_ref()
            .and_then(|d| d.meeting.as_ref())
            .is_some_and(|m| m.state == crate::meeting_store::State::Interrupted);
    let sidecar = |name: &str| -> Result<String> {
        let p = dir.join(name);
        if file(&p) {
            Ok(fs::read_to_string(p)?)
        } else {
            Ok(String::new())
        }
    };
    let saved = sidecar("meeting-title.txt")?;
    let title = session
        .as_ref()
        .and_then(|m| m["calendar_event"]["title"].as_str())
        .filter(|v| !v.trim().is_empty())
        .or_else(|| (!saved.trim().is_empty()).then_some(saved.trim()))
        .or_else(|| {
            doc.as_ref()
                .filter(|_| !meeting)
                .and_then(|d| Path::new(&d.input_source).file_name()?.to_str())
        })
        .unwrap_or("Meeting")
        .to_string();
    let contains = |s: &str| s.to_lowercase().contains(query);
    let text = doc
        .as_ref()
        .map(|d| d.conversation.as_ref().map_or(&d.text, |v| &v.text))
        .map_or("", String::as_str);
    let hit = doc.as_ref().and_then(|d| {
        cues(d)
            .iter()
            .find(|s| contains(&s.text) || s.speaker.as_deref().is_some_and(contains))
    });
    let mut notes = false;
    let note_text;
    let preview = if let Some(s) = hit {
        &s.text
    } else if contains(text) || contains(&title) {
        text
    } else {
        note_text = sidecar("notes.md")?;
        let Some(line) = note_text.lines().find(|line| contains(line)) else {
            return Ok(None);
        };
        notes = true;
        line
    };
    Ok(Some(Item {
        title,
        path,
        meeting,
        modified: stamp,
        bytes,
        audio_bytes,
        archive: serde_json::from_str(&sidecar(".audio-archive")?).ok(),
        preview: preview.chars().take(225).collect(),
        seconds: hit.map(|s| s.start_s),
        notes,
        has_text: !text.trim().is_empty(),
        stopped,
    }))
}
fn scan(root: &Path, query: &str, meetings: bool) -> Result<Catalog> {
    let mut result = Catalog::default();
    let base = root.join("meetings");
    let mut directories = vec![];
    if !base.is_symlink() {
        directories.extend(children(&base)?.into_iter().map(|d| (d, true)));
    }
    if !meetings {
        directories.extend(
            children(root)?
                .into_iter()
                .filter(|p| p != &base)
                .map(|d| (d, false)),
        );
    }
    for (dir, meeting) in directories {
        if !file(&dir.join("transcript.json")) && !(meeting && file(&dir.join("meeting.json"))) {
            continue;
        }
        let mut pending = vec![dir.clone()];
        while let Some(p) = pending.pop() {
            if !meetings {
                pending.extend(
                    children(&p)
                        .unwrap_or_default()
                        .into_iter()
                        .filter(|child| {
                            child
                                .file_name()
                                .is_some_and(|n| n.to_string_lossy().starts_with("part-"))
                                && file(&child.join("transcript.json"))
                        }),
                );
            }
            match load(&p, meeting && p == dir, query) {
                Ok(Some(item)) => result.items.push(item),
                Err(_) => result.unreadable.push(p),
                _ => {}
            }
        }
    }
    result
        .items
        .sort_by(|a, b| b.modified.cmp(&a.modified).then(a.path.cmp(&b.path)));
    Ok(result)
}
pub(crate) fn list(m: &ArgMatches, json: bool) -> Result<String> {
    let base = match m.get_one::<String>("root") {
        Some(p) => PathBuf::from(p),
        None => root()?,
    };
    let latest = m.get_flag("latest");
    let mut report = scan(
        &std::path::absolute(base)?,
        &m.get_one::<String>("query")
            .cloned()
            .unwrap_or_default()
            .to_lowercase(),
        latest || m.get_flag("meetings"),
    )?;
    if let Some(days) = m.get_one::<u32>("older-than-days") {
        let now = std::time::SystemTime::now()
            .duration_since(UNIX_EPOCH)?
            .as_millis() as u64;
        let cutoff = now.saturating_sub(u64::from(*days) * 86_400_000);
        report
            .items
            .retain(|item| item.modified > 0 && item.modified < cutoff);
    }
    if latest {
        report.items.retain(|i| i.stopped && i.has_text);
        report.items.truncate(1)
    }
    if json {
        return Ok(serde_json::to_string(&report)? + "\n");
    }
    for dir in report.unreadable {
        eprintln!("Cannot read {}", dir.display());
    }
    Ok(report
        .items
        .iter()
        .map(|i| {
            format!(
                "{}\t{}\t{} bytes\t{}\t{}\n",
                i.path.display(),
                i.title,
                i.bytes,
                i.seconds
                    .map(crate::output::format_hhmmss)
                    .unwrap_or_default(),
                i.preview.replace('\n', " ")
            )
        })
        .collect())
}
fn snapshot(
    original: &BenchmarkResult,
    rows: &[TranscriptSegment],
    breaks: &[usize],
) -> BenchmarkResult {
    let mut doc = original.clone();
    doc.timeline = None;
    doc.transcript_source = "reviewed".into();
    doc.chunks.clear();
    doc.chunk_count = 0;
    doc.segments = Some(rows.to_vec());
    let mut paragraphs = vec![];
    let mut start = 0;
    for end in breaks.iter().copied().chain([rows.len()]) {
        paragraphs.extend(crate::output::conversation::paragraphs(&rows[start..end]));
        start = end;
    }
    doc.text = paragraphs
        .iter()
        .map(|p| p.text.as_str())
        .collect::<Vec<_>>()
        .join("\n\n");
    doc.conversation = Some(Conversation {
        text: doc.text.clone(),
        segments: rows.to_vec(),
        paragraphs,
    });
    doc
}
pub(crate) fn review(m: &ArgMatches, json: bool) -> Result<String> {
    let path = std::path::absolute(m.get_one::<String>("document").unwrap())?;
    let parent = path.parent().context("missing document directory")?;
    use std::hash::{DefaultHasher, Hasher};
    let _writer = if m.contains_id("cue") {
        let lock = fs::File::options()
            .create(true)
            .truncate(false)
            .write(true)
            .open(parent.join(".review.lock"))?;
        lock.try_lock().context("another edit is in progress")?;
        Some(lock)
    } else {
        None
    };
    ensure!(file(&path), "expected a regular transcript file");
    let bytes = fs::read(&path)?;
    let mut hash = DefaultHasher::new();
    hash.write(&bytes);
    let revision = format!("{:016x}", hash.finish());
    ensure!(
        m.get_one::<String>("expect").is_none_or(|s| s == &revision),
        "this transcript has changed. Reopen the review before saving"
    );
    let original = decode(&bytes)?;
    let mut rows = cues(&original).to_vec();
    let mut gaps = vec![];
    let mut through = 0f64;
    for (i, s) in rows.iter().enumerate() {
        if i > 0 && s.start_s - through >= 300.0 {
            gaps.push(i + 1)
        }
        through = through.max(s.end_s);
    }
    let Some(number) = m.get_one::<usize>("cue") else {
        if json {
            return Ok(
                serde_json::json!({"revision":revision,"segments":rows,"suggested_splits":gaps})
                    .to_string()
                    + "\n",
            );
        }
        return Ok(rows
            .iter()
            .enumerate()
            .map(|(i, s)| {
                format!(
                    "{}\t{}\t{}\t{}\n",
                    i + 1,
                    crate::output::format_hhmmss(s.start_s),
                    s.speaker.as_deref().unwrap_or(""),
                    s.text
                )
            })
            .collect());
    };
    ensure!(
        *number > 0 && *number <= rows.len(),
        "passage number out of range"
    );
    let i = number - 1;
    let mut breaks: Vec<usize> = if original.transcript_source == "reviewed" {
        let old: serde_json::Value = serde_json::from_slice(&bytes)?;
        old.get("paragraph_breaks")
            .cloned()
            .map(serde_json::from_value)
            .transpose()?
            .unwrap_or_default()
    } else {
        vec![]
    };
    breaks.sort_unstable();
    breaks.dedup();
    ensure!(
        breaks.iter().all(|&n| n > 0 && n < rows.len()),
        "invalid saved paragraph"
    );
    let mut outputs = vec![];
    if m.get_flag("split") {
        ensure!(i > 0, "both parts must contain speech");
        let mut parts = vec![];
        for (n, slice) in [&rows[..i], &rows[i..]].into_iter().enumerate() {
            let dir = tempfile::Builder::new()
                .prefix("part-")
                .tempdir_in(parent)?;
            let offset = if n == 0 { 0 } else { i };
            let retained: Vec<_> = breaks
                .iter()
                .filter_map(|&v| v.checked_sub(offset))
                .filter(|&v| v > 0 && v < slice.len())
                .collect();
            let mut doc = serde_json::to_value(snapshot(&original, slice, &retained))?;
            doc["paragraph_breaks"] = serde_json::json!(retained);
            fs::write(
                dir.path().join("transcript.json"),
                serde_json::to_vec(&doc)?,
            )?;
            fs::write(
                dir.path().join("meeting-title.txt"),
                format!(
                    "Part {} · {}",
                    n + 1,
                    crate::output::format_hhmmss(slice[0].start_s)
                ),
            )?;
            parts.push(dir);
        }
        for dir in parts {
            outputs.push(dir.keep().join("transcript.json"));
        }
    } else {
        let mut changed = false;
        if let Some(p) = m.get_one::<String>("text-file") {
            let text = crate::notes_input::read_transcript(p)?;
            ensure!(!text.trim().is_empty(), "empty correction");
            rows[i].text = text.trim().into();
            changed = true;
        }
        if let Some(label) = m.get_one::<String>("speaker") {
            let label = label.trim();
            ensure!(
                !label.is_empty() && !label.contains(['\r', '\n']),
                "enter one speaker name"
            );
            let old = rows[i].speaker.clone();
            if m.get_flag("all") {
                ensure!(old.is_some(), "cannot rename all unknown voices");
                for row in &mut rows {
                    if row.speaker == old {
                        row.speaker = Some(label.into());
                    }
                }
            } else {
                rows[i].speaker = Some(label.into());
            }
            changed = true;
        }
        if m.get_flag("paragraph") {
            ensure!(i > 0, "already the first paragraph");
            breaks.push(i);
            changed = true;
        }
        ensure!(changed, "specify a correction, speaker, paragraph or split");
        breaks.sort_unstable();
        breaks.dedup();
        ensure!(
            breaks.iter().all(|n| *n < rows.len()),
            "invalid saved paragraph"
        );
        let mut doc = serde_json::to_value(snapshot(&original, &rows, &breaks))?;
        doc["paragraph_breaks"] = serde_json::json!(breaks);
        let output = parent.join("reviewed.json");
        let mut file = tempfile::NamedTempFile::new_in(parent)?;
        serde_json::to_writer(&mut file, &doc)?;
        file.flush()?;
        ensure!(
            fs::read(&path)? == bytes,
            "this transcript changed while saving"
        );
        if path == output && original.transcript_source == "reviewed" {
            file.persist(&output)?;
        } else {
            file.persist_noclobber(&output)
                .context("reviewed.json already exists. Open that copy to continue editing")?;
        }
        outputs.push(output);
    }
    if json {
        return Ok(serde_json::json!({"documents":outputs}).to_string() + "\n");
    }
    Ok(outputs
        .iter()
        .map(|p| format!("{}\n", p.display()))
        .collect())
}
