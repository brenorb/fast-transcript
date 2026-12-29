//! Personal spelling rules at the shared speech-engine boundary.
use crate::engine::SpeechEngine;
use anyhow::{ensure, Context, Result};
use clap::{Arg, ArgMatches, Command};
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
};
use transcribe_rs::TranscriptionResult;

type Rules = BTreeMap<String, String>;

pub(crate) fn command() -> Command {
    Command::new("vocabulary")
        .about("List or edit personal spellings for new local recognition")
        .subcommand(
            Command::new("set")
                .arg(Arg::new("heard").required(true))
                .arg(Arg::new("spelling").required(true)),
        )
        .subcommand(Command::new("remove").arg(Arg::new("heard").required(true)))
        .subcommand(Command::new("test").arg(Arg::new("text").required(true)))
}

fn path() -> PathBuf {
    std::env::var_os("FSCRIPT_VOCABULARY_FILE")
        .map(PathBuf::from)
        .or_else(|| {
            std::env::var_os("FSCRIPT_CONFIG_FILE")
                .map(|p| PathBuf::from(p).with_file_name("vocabulary.json"))
        })
        .unwrap_or_else(|| crate::settings::config_directory().join("vocabulary.json"))
}

fn word(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}
fn validate(key: &str, value: &str) -> Result<()> {
    ensure!(
        !key.is_empty()
            && key.len() <= 200
            && key.chars().next().is_some_and(word)
            && key.chars().last().is_some_and(word)
            && !key.chars().any(char::is_control),
        "use a phrase starting and ending with a letter or number (up to 200 bytes)"
    );
    ensure!(
        !value.trim().is_empty() && value.len() <= 200 && !value.chars().any(char::is_control),
        "use a single-line spelling (up to 200 bytes)"
    );
    Ok(())
}
fn read(path: &Path) -> Result<Rules> {
    if !path.try_exists()? {
        return Ok(Rules::new());
    }
    let metadata = path.symlink_metadata()?;
    ensure!(
        metadata.is_file() && metadata.len() <= 1_000_000,
        "expected a regular vocabulary file up to 1 MB"
    );
    let rules: Rules =
        serde_json::from_slice(&fs::read(path)?).context("invalid vocabulary file")?;
    for (key, value) in &rules {
        validate(key, value)?;
    }
    Ok(rules)
}

// Match at original Unicode boundaries. Longest match wins, and emitted text
// is never considered for a second substitution.
fn replace(text: &str, rules: &Rules) -> String {
    let mut out = String::with_capacity(text.len());
    let mut cursor = 0;
    for (start, c) in text.char_indices() {
        if start < cursor || !word(c) || text[..start].chars().next_back().is_some_and(word) {
            continue;
        }
        let mut key = String::new();
        let mut hit = None;
        for (offset, ch) in text[start..].char_indices() {
            key.extend(ch.to_lowercase());
            if key.len() > 200 {
                break;
            }
            let end = start + offset + ch.len_utf8();
            if !text[end..].starts_with(word) {
                if let Some(value) = rules.get(&key) {
                    hit = Some((end, value))
                }
            }
            if !rules
                .range(key.clone()..)
                .next()
                .is_some_and(|(s, _)| s.starts_with(&key))
            {
                break;
            }
        }
        if let Some((end, value)) = hit {
            out.push_str(&text[cursor..start]);
            out.push_str(value);
            cursor = end;
        }
    }
    out.push_str(&text[cursor..]);
    out
}
pub(crate) fn run(m: &ArgMatches, json: bool) -> Result<String> {
    let path = std::path::absolute(path())?;
    let action = m.subcommand();
    let updating = matches!(m.subcommand_name(), Some("set" | "remove"));
    let parent = path.parent().context("no vocabulary directory")?;
    let _lock = if updating {
        fs::create_dir_all(parent)?;
        let lock = fs::OpenOptions::new()
            .create(true)
            .truncate(false)
            .write(true)
            .open(path.with_extension("vocabulary.lock"))?;
        lock.lock()?;
        Some(lock)
    } else {
        None
    };
    let mut rules = read(&path)?;
    if let Some((action, values)) = action {
        if action == "test" {
            let text = replace(values.get_one::<String>("text").unwrap(), &rules);
            return Ok(if json {
                serde_json::json!({"text":text}).to_string()
            } else {
                text
            } + "\n");
        }
        let key = values
            .get_one::<String>("heard")
            .unwrap()
            .trim()
            .to_lowercase();
        if action == "set" {
            let value = values.get_one::<String>("spelling").unwrap().trim();
            validate(&key, value)?;
            rules.insert(key, value.to_owned());
        } else {
            ensure!(rules.remove(&key).is_some(), "no matching vocabulary entry");
        }
        let mut temp = tempfile::NamedTempFile::new_in(parent)?;
        serde_json::to_writer_pretty(&mut temp, &rules)?;
        ensure!(
            temp.as_file().metadata()?.len() <= 1_000_000,
            "vocabulary exceeds 1 MB"
        );
        temp.as_file().sync_all()?;
        temp.persist(&path)?;
    }
    if json {
        return Ok(serde_json::to_string(&rules)? + "\n");
    }
    Ok(rules.iter().map(|(a, b)| format!("{a} → {b}\n")).collect())
}
struct PersonalEngine {
    engine: Box<dyn SpeechEngine + Send>,
    rules: Rules,
}
pub(crate) fn wrap(engine: Box<dyn SpeechEngine + Send>) -> Box<dyn SpeechEngine + Send> {
    match read(&path()) {
        Ok(rules) if !rules.is_empty() => Box::new(PersonalEngine { engine, rules }),
        Ok(_) => engine,
        Err(e) => {
            eprintln!("Skipping unreadable vocabulary: {e}");
            engine
        }
    }
}
impl SpeechEngine for PersonalEngine {
    fn transcribe(&mut self, samples: &[f32]) -> Result<TranscriptionResult> {
        let mut result = self.engine.transcribe(samples)?;
        result.text = replace(&result.text, &self.rules);
        for cue in result.segments.iter_mut().flatten() {
            cue.text = replace(&cue.text, &self.rules)
        }
        Ok(result)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn phrases_are_whole_unicode_words_longest_first_and_single_pass() {
        let rules = Rules::from([
            ("bit".into(), "little".into()),
            ("bit coin".into(), "Bitcoin".into()),
            ("bitcoin".into(), "BTC".into()),
            ("café".into(), "Café".into()),
        ]);
        assert_eq!(
            replace(
                "BIT coin, bitcoin, bit. orbit bitstream _bit bit1 CAFÉ!",
                &rules
            ),
            "Bitcoin, BTC, little. orbit bitstream _bit bit1 Café!"
        );
    }
}
