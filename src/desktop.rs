//! Explicit macOS preferences and responses to the app's quiet-meeting reminder.
use anyhow::{ensure, Context, Result};
use clap::{Arg, ArgMatches, Command};
use std::path::Path;

pub(crate) fn command() -> Command {
    Command::new("desktop")
        .about("Read desktop preferences, change a preference or snooze an open reminder")
        .arg(
            Arg::new("paste")
                .long("paste")
                .value_parser(["on", "off"])
                .help("Automatic paste after shortcut dictation on next launch"),
        )
        .arg(
            Arg::new("naming-agent")
                .long("naming-agent")
                .conflicts_with("paste")
                .help("Agent for automatic meeting titles on next launch, or off"),
        )
        .arg(
            Arg::new("snooze")
                .long("snooze")
                .conflicts_with_all(["paste", "naming-agent"])
                .help("Keep recording for another five quiet minutes in this session"),
        )
}

pub(crate) fn run(m: &ArgMatches, json: bool) -> Result<String> {
    if let Some(directory) = m.get_one::<String>("snooze") {
        let path = Path::new(directory);
        ensure!(
            crate::meeting_store::inspect(path)?.state == crate::meeting_store::State::Recording,
            "this session is not recording"
        );
        let prompt = path.join(".quiet-reminder");
        let metadata = prompt
            .symlink_metadata()
            .context("no open quiet reminder in this session")?;
        ensure!(
            metadata.is_file() && metadata.len() == 36,
            "invalid reminder"
        );
        let id = std::fs::read_to_string(&prompt)?;
        ensure!(
            id.chars().all(|c| c.is_ascii_hexdigit() || c == '-'),
            "invalid reminder ID"
        );
        let mut file = tempfile::NamedTempFile::new_in(path)?;
        std::io::Write::write_all(&mut file, id.as_bytes())?;
        file.persist(path.join(".quiet-reply"))?;
        return Ok(if json {
            "{\"snooze_requested\":true}\n"
        } else {
            "Requested five more quiet minutes.\n"
        }
        .into());
    }
    preferences(m, json)
}

#[cfg(not(target_os = "macos"))]
fn preferences(_: &ArgMatches, _: bool) -> Result<String> {
    anyhow::bail!("desktop preferences require macOS")
}

#[cfg(target_os = "macos")]
fn preferences(m: &ArgMatches, json: bool) -> Result<String> {
    use objc2::AnyThread;
    use objc2_foundation::{NSString, NSUserDefaults};
    let domain = std::env::var("FSCRIPT_APP_PREFERENCES_SUITE")
        .unwrap_or_else(|_| "com.brenorb.fast-transcript".into());
    ensure!(
        !domain.is_empty()
            && !domain.starts_with('-')
            && domain
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || "._-".contains(c)),
        "invalid preferences suite"
    );
    let defaults = NSUserDefaults::initWithSuiteName(
        NSUserDefaults::alloc(),
        Some(&NSString::from_str(&domain)),
    )
    .context("cannot access desktop preferences")?;
    let paste_key = NSString::from_str("pasteAfterDictation");
    let name_key = NSString::from_str("meetingTitleAgent");
    if let Some(value) = m.get_one::<String>("paste") {
        defaults.setBool_forKey(value == "on", &paste_key);
    }
    if let Some(name) = m.get_one::<String>("naming-agent") {
        if name != "off" {
            crate::agents::AgentStore::configured()
                .load()?
                .require_name(name)?;
        }
        let value = NSString::from_str(if name == "off" { "" } else { name });
        // SAFETY: NSString is an immutable property list value, as required by NSUserDefaults.
        unsafe {
            defaults.setObject_forKey(Some(&value), &name_key);
        }
    }
    ensure!(
        defaults.synchronize(),
        "could not synchronize desktop preferences"
    );
    let paste = defaults.boolForKey(&paste_key);
    let name = defaults
        .stringForKey(&name_key)
        .map(|s| s.to_string())
        .unwrap_or_default();
    let naming = if name.is_empty() { "off" } else { &name };
    if json {
        return Ok(
            serde_json::json!({"automatic_paste":paste,"naming_agent":naming}).to_string() + "\n",
        );
    }
    Ok(format!(
        "Next launch · automatic paste {} · meeting naming {naming}\n",
        if paste { "on" } else { "off" }
    ))
}
