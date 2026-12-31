//! Verified session copies and reversible local audio offloading.
use crate::meeting_store::{self, Lock, State, Track};
use anyhow::{ensure, Context, Result};
use clap::{Arg, ArgMatches, Command};
use std::{
    fs::{self, File},
    io::Read,
    path::{Path, PathBuf},
};

pub(crate) fn command() -> Command {
    Command::new("storage")
        .about("Back up a meeting, archive its audio, or restore missing tracks")
        .arg(Arg::new("session").required(true))
        .arg(
            Arg::new("backup")
                .long("backup")
                .help("Copy to a new private subfolder under this directory"),
        )
        .arg(
            Arg::new("archive")
                .long("archive")
                .help("Make a verified backup here, then remove the session's local PCM copies"),
        )
        .arg(
            Arg::new("restore")
                .long("restore")
                .help("Restore absent PCM from an existing matching backup folder"),
        )
        .group(
            clap::ArgGroup::new("operation")
                .args(["backup", "archive", "restore"])
                .required(true),
        )
}

fn check_copy(a: &Path, b: &Path) -> Result<()> {
    ensure!(
        super::file(a) && super::file(b),
        "expected two regular files"
    );
    let (mut a, mut b) = (File::open(a)?, File::open(b)?);
    let mut first = vec![0; 128 * 1024];
    let mut second = vec![0; 128 * 1024];
    loop {
        let n = a.read(&mut first)?;
        if n == 0 {
            ensure!(b.read(&mut second)? == 0, "copied file has trailing data");
            return Ok(());
        }
        b.read_exact(&mut second[..n])?;
        ensure!(first[..n] == second[..n], "copied bytes differ");
    }
}
fn copy(from: &Path, to: &Path) -> Result<()> {
    ensure!(
        super::file(from),
        "expected a regular file at {}",
        from.display()
    );
    let mut temporary = tempfile::NamedTempFile::new_in(to.parent().unwrap())?;
    std::io::copy(&mut File::open(from)?, &mut temporary)?;
    temporary.as_file().sync_all()?;
    check_copy(from, temporary.path())?;
    temporary.persist_noclobber(to)?;
    Ok(())
}
fn validate(dir: &Path, manifest: &meeting_store::Manifest) -> Result<()> {
    for track in Track::ALL {
        let path = dir.join(track.filename());
        let bytes = manifest.track_frames[track.index()]
            .checked_mul(2)
            .context("invalid frame count")?;
        ensure!(
            super::file(&path) && path.metadata()?.len() == bytes,
            "missing or incomplete audio at {}",
            path.display()
        );
    }
    Ok(())
}

fn copy_documents(from: &Path, to: &Path, depth: usize) -> Result<()> {
    ensure!(depth < 32, "too many nested transcript parts");
    for name in [
        "meeting.json",
        "transcript.json",
        "reviewed.json",
        "notes.md",
        "meeting-title.txt",
    ] {
        let input = from.join(name);
        if input.try_exists()? {
            copy(&input, &to.join(name))?
        }
    }
    for part in super::children(from)? {
        let name = part.file_name().unwrap();
        if name.to_string_lossy().starts_with("part-") && super::file(&part.join("transcript.json"))
        {
            fs::create_dir(to.join(name))?;
            copy_documents(&part, &to.join(name), depth + 1)?;
        }
    }
    Ok(())
}
pub(crate) fn run(m: &ArgMatches, json: bool) -> Result<String> {
    let input = Path::new(m.get_one::<String>("session").unwrap());
    ensure!(
        input.symlink_metadata()?.is_dir(),
        "choose a regular meeting folder"
    );
    let dir = input.canonicalize()?;
    let _lock = Lock::acquire(&dir, false)?;
    let manifest = meeting_store::inspect(&dir)?;
    ensure!(
        manifest.state != State::Recording,
        "finish or recover this meeting before managing its files"
    );
    let marker = dir.join(".audio-archive");
    let (action, backup) = if let Some(restore) = m.get_one::<String>("restore") {
        let backup = PathBuf::from(restore).canonicalize()?;
        ensure!(
            backup != dir && meeting_store::inspect(&backup)? == manifest,
            "backup belongs to a different session"
        );
        validate(&backup, &manifest)?;
        for t in Track::ALL {
            let dest = dir.join(t.filename());
            if dest.try_exists()? {
                check_copy(&backup.join(t.filename()), &dest)?
            }
        }
        for t in Track::ALL {
            let dest = dir.join(t.filename());
            if !dest.try_exists()? {
                copy(&backup.join(t.filename()), &dest)?
            }
        }
        validate(&dir, &manifest)?;
        if super::file(&marker) {
            fs::remove_file(&marker)?
        }
        ("restored", backup)
    } else {
        let archive = m.get_one::<String>("archive");
        let destination =
            Path::new(archive.or(m.get_one::<String>("backup")).unwrap()).canonicalize()?;
        ensure!(
            destination.is_dir() && !destination.starts_with(&dir),
            "choose an existing folder outside the session"
        );
        validate(&dir, &manifest)?;
        if archive.is_some() {
            ensure!(!marker.try_exists()?, "this session already has an archive");
            let doc = super::read(&dir.join("transcript.json"))
                .context("archive requires a readable saved transcript")?;
            ensure!(
                !doc.text.trim().is_empty() || !super::cues(&doc).is_empty(),
                "archive requires a transcript with speech"
            );
        }
        let folder = tempfile::Builder::new()
            .prefix(&format!("Fast-Transcript-{}-", manifest.started_at_unix_ms))
            .tempdir_in(destination)?;
        copy_documents(&dir, folder.path(), 0)?;
        File::create(folder.path().join(".lock"))?;
        for t in Track::ALL {
            copy(&dir.join(t.filename()), &folder.path().join(t.filename()))?
        }
        validate(folder.path(), &manifest)?;
        ensure!(
            meeting_store::inspect(folder.path())? == manifest,
            "meeting changed during backup"
        );
        #[cfg(unix)]
        File::open(folder.path())?.sync_all()?;
        let backup = folder.keep();
        if archive.is_some() {
            let mut file = tempfile::NamedTempFile::new_in(&dir)?;
            serde_json::to_writer(&mut file, &backup)?;
            file.as_file().sync_all()?;
            file.persist_noclobber(&marker)?;
            for t in Track::ALL {
                let source = dir.join(t.filename());
                check_copy(&source, &backup.join(t.filename()))?;
                fs::remove_file(&source)
                    .with_context(|| format!("restore tracks from {}", backup.display()))?;
            }
            ("archived", backup)
        } else {
            ("copied", backup)
        }
    };
    if json {
        return Ok(serde_json::json!({"action":action,"backup":backup}).to_string() + "\n");
    }
    Ok(format!("Meeting {action} · {}\n", backup.display()))
}
