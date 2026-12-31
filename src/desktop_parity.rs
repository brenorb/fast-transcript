//! Validate the same inventory that SwiftSyntax checks against the desktop.
//! Parse examples without running a command, starting capture or contacting an agent.
use crate::{cli, control, meeting_watch, meetings, recording};
use anyhow::{bail, ensure, Context, Result};
use serde::Deserialize;
use std::collections::HashSet;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Action {
    name: String,
    gui: Vec<String>,
    cli: Vec<String>,
    tests: Vec<String>,
}

fn validate(example: &str) -> Result<()> {
    let mut lines = example.lines();
    let args: Vec<String> = lines
        .next()
        .context("missing fscript arguments")?
        .split_whitespace()
        .map(String::from)
        .collect();
    let first = args.first().context("empty command")?.as_str();
    // An unknown subcommand can otherwise silently parse as a media filename.
    let supervised = if let Some(action) = control::arguments(&args) {
        control::validate_arguments(&action)?;
        control::needs_supervision(&action)
    } else {
        ensure!(
            first.starts_with("--") && args.iter().any(|arg| arg == "--"),
            "unknown action {first} or missing -- before media input"
        );
        cli::parse_args(&args)?;
        args.iter().any(|arg| arg == "--stream")
    };
    for request in lines {
        if request == "SIGTERM" {
            ensure!(supervised, "expected a supervised CLI operation");
            continue;
        }
        ensure!(
            args.iter().any(|arg| arg == "--control"),
            "missing --control"
        );
        match first {
            "record" => {
                serde_json::from_str::<recording::Request>(request)?;
            }
            "meeting" if args.get(1).is_some_and(|arg| arg == "watch") => {
                serde_json::from_str::<meeting_watch::Request>(request)?;
            }
            "meeting" => {
                serde_json::from_str::<meetings::Request>(request)?;
            }
            _ => bail!("no control input for {first}"),
        }
    }
    Ok(())
}

#[test]
fn desktop_actions_have_valid_cli_examples_and_regression_tests() -> Result<()> {
    let actions: Vec<Action> = serde_json::from_str(include_str!("../tests/desktop_actions.json"))?;
    let mut names = HashSet::new();
    ensure!(!actions.is_empty());
    for Action {
        name,
        gui,
        cli,
        tests,
    } in actions
    {
        ensure!(
            !name.trim().is_empty() && names.insert(name.clone()),
            "empty or duplicate action {name}"
        );
        ensure!(
            !gui.is_empty() && !cli.is_empty() && !tests.is_empty(),
            "{name} needs GUI controls, CLI examples and tests"
        );
        for key in &gui {
            if let Some(format) = key.strip_prefix("Workspace ExportFormat.") {
                ensure!(
                    cli.iter().any(|example| {
                        let args: Vec<_> = example.split_whitespace().collect();
                        args.first() == Some(&"export")
                            && args.windows(2).any(|pair| pair == ["--format", format])
                    }),
                    "{key} needs a matching export --format example"
                );
            }
        }
        for example in cli {
            validate(&example).with_context(|| format!("{name}: fscript {example}"))?;
        }
        for test in tests {
            let (file, function) = test.split_once('#').context("expected path#test_name")?;
            let declaration = if file.starts_with("tests/test_") && file.ends_with("_cli.py") {
                ensure!(function.starts_with("test_"));
                format!("def {function}(")
            } else {
                ensure!(file.starts_with("src/") && file.ends_with(".rs"));
                format!("fn {function}(")
            };
            ensure!(!file.contains(".."));
            let source =
                std::fs::read_to_string(file).with_context(|| format!("{name}: {file}"))?;
            ensure!(
                source
                    .lines()
                    .any(|s| s.trim_start().starts_with(&declaration)),
                "{name}: missing regression test {test}"
            );
        }
    }
    Ok(())
}

#[test]
fn reject_missing_commands_flags_and_incompatible_control_requests() {
    for example in [
        "vanished",
        "--json vanished",
        "meeting vanished",
        "--stream --vanished -- audio.wav",
        "export transcript.json --format vanished",
        "notes transcript.json --vanished",
        "meeting --json\n{\"action\":\"stop\"}",
        "meeting --control\n{\"action\":\"vanished\"}",
        "meeting watch --control --json\n{\"action\":\"stop\"}",
        "models --json\nSIGTERM",
    ] {
        assert!(
            validate(example).is_err(),
            "unexpectedly accepted {example}"
        );
    }
}
