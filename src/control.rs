//! Explicit actions under the single fscript executable; all jobs share Rust services.

use anyhow::{bail, Context, Result};
use clap::{Arg, ArgAction, ArgMatches, Command};
use std::path::PathBuf;

/// Known action names are reserved. Use ./notes or -- notes for a literal file.
/// Recognize only flags shared by both interfaces, never skip option values.
pub(crate) fn arguments(raw: &[String]) -> Option<Vec<String>> {
    let position = raw
        .iter()
        .position(|arg| !matches!(arg.as_str(), "--json" | "--quiet" | "-q"))?;
    let command = command();
    let is_action = |name: &str| {
        command
            .get_subcommands()
            .any(|action| action.get_name() == name)
    };
    if is_action(&raw[position]) {
        return Some(raw.to_vec());
    }
    if raw[position] == "help" && raw.get(position + 1).is_some_and(|arg| is_action(arg)) {
        let mut args = raw[..position].to_vec();
        args.extend_from_slice(&raw[position + 1..]);
        args.push("--help".into());
        return Some(args);
    }
    None
}

pub(crate) fn validate_arguments(raw: &[String]) -> std::result::Result<(), clap::Error> {
    matches(raw).map(|_| ())
}

#[cfg(test)]
mod routing_tests {
    use super::*;

    fn args(values: &[&str]) -> Vec<String> {
        values.iter().map(|value| (*value).into()).collect()
    }

    #[test]
    fn actions_share_one_entrypoint_without_consuming_media_option_values() {
        for action in [
            "notes",
            "export",
            "models",
            "agents",
            "skill",
            "record",
            "meeting",
            "stop",
            "calls",
            "calendar",
            "permissions",
        ] {
            assert_eq!(arguments(&args(&[action])), Some(args(&[action])));
            assert!(arguments(&args(&["--quiet", "--json", action])).is_some());
            assert!(arguments(&args(&["--", action])).is_none());
            assert!(arguments(&args(&["--model", action, "audio.wav"])).is_none());
            for index in 0..250 {
                assert!(arguments(&[format!("./{action}"), format!("/tmp/{index}")]).is_none());
                assert!(arguments(&[format!("{action}-{index}.wav")]).is_none());
            }
        }
        assert_eq!(
            arguments(&args(&["help", "models", "set"])),
            Some(args(&["models", "set", "--help"]))
        );
    }
}

fn command() -> Command {
    Command::new("fscript").version(env!("CARGO_PKG_VERSION"))
        .about("Transcription jobs and external-agent notes")
        .color(clap::ColorChoice::Never)
        .arg(Arg::new("quiet").long("quiet").short('q').global(true).action(ArgAction::SetTrue).help("Suppress status; keep results and errors"))
        .arg(Arg::new("json").long("json").global(true).action(ArgAction::SetTrue).help("Print machine-readable results or live session events"))
        .arg(Arg::new("manual").long("manual").global(true).action(ArgAction::SetTrue).help("Read the complete offline control manual"))
        .arg(Arg::new("man-page").long("man-page").action(ArgAction::SetTrue).help("Export the control manual for man(1)"))
        .subcommand(Command::new("updates").about("Check GitHub for a macOS release for this architecture"))
        .subcommand(crate::library::storage::command())
        .subcommand(crate::library::batch::command())
        .subcommand(crate::vocabulary::command())
        .subcommand(crate::desktop::command())
        .subcommand(crate::library::memory::command())
        .subcommand(crate::playback::command())
        .subcommand(crate::library::library_command())
        .subcommand(crate::library::review_command())
        .subcommand(Command::new("skill").about("Print the bundled agent skill")
            .subcommand(Command::new("path").about("Print a local path to the bundled skill")))
        .subcommand(Command::new("permissions").about("Inspect automatic-paste access without prompting")
            .after_help("Inspection does not open Settings, record audio, or post keys. Only --request paste asks macOS for access; it never resets an existing grant. Run it from the app or terminal that will deliver text, since grants depend on that process's code identity.")
            .arg(Arg::new("request").long("request").value_parser(["paste"]).help("Explicitly request automatic-paste access; may show a macOS permission prompt")))
        .subcommand(Command::new("calls").about("Inspect call-app audio activity without recording")
            .after_help("Examples:\n  fscript calls\n  fscript calls --json\n  fscript calls --watch --json\n  fscript calls --watch --duration 30\n\nA snapshot reports candidates, not a confirmed call. Watch confirms five seconds of microphone and output activity attributed to the same app, and ends after twenty seconds of confirmed microphone absence. Unknown observations reset timing. No audio/video, calendar, app windows, model, or permission prompt is opened. Ctrl-C cancels inspection.")
            .arg(Arg::new("watch").long("watch").action(ArgAction::SetTrue).help("Watch confirmed call starts/ends; --json streams versioned JSONL"))
            .arg(Arg::new("duration").long("duration").requires("watch").help("Stop watching automatically after positive finite seconds")))
        .subcommand(Command::new("calendar").about("Inspect connected macOS calendars without prompting")
            .after_help("Examples:\n  fscript calendar\n  fscript calendar --json\n  fscript calendar connect\n  fscript calendar disconnect\n  fscript calendar match 2026-11-27T14:00:00Z 2026-11-27T15:00:00Z --json\n\nThe default window is the next 24 hours. Supply both --start and --end for another RFC 3339 period. Only Connect can request macOS full calendar access (read/write OS scope); Fast Transcript only reads event metadata. Calendar times do not start recording. Disconnect disables calendar meeting names; manage OS access in System Settings.")
            .arg(Arg::new("start").long("start").requires("end").help("Beginning of the requested period, RFC 3339 with timezone"))
            .arg(Arg::new("end").long("end").requires("start").help("Exclusive end of the requested period, RFC 3339 with timezone"))
            .subcommand(Command::new("connect").about("Request macOS calendar access and enable local meeting names"))
            .subcommand(Command::new("status").about("Inspect calendar authorization and naming preference without reading events"))
            .subcommand(Command::new("disconnect").about("Disable calendar meeting names without changing OS grants"))
            .subcommand(Command::new("match").about("Find the best calendar context for a full recording interval")
                .arg(Arg::new("start").required(true).help("Recording start, RFC 3339 with timezone"))
                .arg(Arg::new("end").required(true).help("Recording end, RFC 3339 with timezone"))))
        .subcommand(Command::new("record").about("Dictate using the default microphone")
            .after_help("Examples:\n  fscript record\n  fscript record --duration 10\n  fscript record --control --json\n  fscript record --hotkey\n\nCtrl-C finishes bare/duration capture; a second interrupt cancels. In --control/--hotkey mode, Ctrl-C cancels. Control mode reads JSONL start/stop/cancel/shutdown requests on stdin and keeps the model loaded.")
            .arg(Arg::new("duration").long("duration").conflicts_with_all(["control", "hotkey"]).help("Stop automatically after this many seconds of microphone capture"))
            .arg(Arg::new("control").long("control").action(ArgAction::SetTrue).help("Serve explicit JSONL recording requests on stdin with one warm model"))
            .arg(Arg::new("warm-on-start").long("warm-on-start").requires("control").conflicts_with_all(["hotkey","defer-model"]).action(ArgAction::SetTrue).help("Load the model in the background when the first recording starts"))
            .arg(Arg::new("defer-model").long("defer-model").requires("control").conflicts_with("hotkey").action(ArgAction::SetTrue).help("Load the model after the first clip stops, then reuse it"))
            .arg(Arg::new("hotkey").long("hotkey").num_args(0..=1).default_missing_value("auto").value_parser(["auto", "ctrl+shift+space", "ctrl+shift+d", "ctrl+shift+period"]).help("Keep a warm global hold shortcut; auto chooses the first available chord"))
            .arg(Arg::new("output-dir").long("output-dir").help("Save each completed JSON transcript in a unique child directory"))
            .arg(Arg::new("model").long("model").help("Override the shared speech-model preference"))
            .arg(Arg::new("device").long("device").default_value("auto").help("Inference device; auto, cpu, mps, mlx, or cuda as supported by the model"))
            .arg(Arg::new("model-dir").long("model-dir").help("Existing speech-model directory")))
        .subcommand(Command::new("meeting").about("Record and transcribe microphone and system audio live")
            .after_help("Examples:\n  fscript meeting\n  fscript meeting --duration 60\n  fscript meeting --control --json\n  fscript meeting status ./meetings/SESSION\n  fscript meeting recover ./meetings/SESSION\n  fscript meeting transcribe ./meetings/SESSION\n\nCtrl-C stops capture and finishes pending transcription; a second interrupt cancels. In --control mode, Ctrl-C cancels immediately. Both tracks are saved continuously in a new child of ./meetings. Live preview goes to stderr; stdout prints the completed transcript path. Final recognition uses longer context and may revise preview text. Control mode accepts one JSONL start/stop/cancel/shutdown session. Closing stdin interrupts the session and retains recoverable audio.")
            .arg(Arg::new("duration").long("duration").conflicts_with("control").help("Stop capture automatically after this many seconds"))
            .arg(Arg::new("control").long("control").action(ArgAction::SetTrue).help("Wait for JSONL start/stop requests on stdin"))
            .arg(Arg::new("output-dir").long("output-dir").default_value("meetings").help("Parent directory for a new private meeting session"))
            .arg(Arg::new("model").long("model").help("Override the shared speech-model preference"))
            .arg(Arg::new("device").long("device").default_value("auto").help("Inference device supported by the model"))
            .arg(Arg::new("model-dir").long("model-dir").help("Existing speech-model directory"))
            .subcommand(Command::new("auto").about("Inspect or save the desktop automatic-recording preference")
                .arg(Arg::new("action").value_parser(["status", "enable", "disable"]).default_value("status")))
            .subcommand(Command::new("watch").about("Record confirmed calls automatically until cancelled")
                .after_help("This foreground action explicitly arms automatic recording, regardless of the desktop startup preference. The same app must use microphone and output for five seconds; twenty seconds of confirmed absence ends only the automatically owned session. --control requires an explicit accept for each offered episode; closing stdin cancels the watcher. Manual Stop suppresses restarting the same call. One watcher/capture per configuration profile. Ctrl-C cancels the entire job and retains saved audio. --duration finishes active capture and drains recognition before exiting.")
                .arg(Arg::new("control").long("control").action(ArgAction::SetTrue).help("Offer detected episodes and wait for JSONL accept/skip/stop/cancel/suppress/shutdown requests"))
                .arg(Arg::new("duration").long("duration").help("Positive finite seconds to watch; then finish pending recording"))
                .arg(Arg::new("output-dir").long("output-dir").default_value("meetings").help("Parent directory for private meeting sessions"))
                .arg(Arg::new("model").long("model").help("Override the shared speech-model preference"))
                .arg(Arg::new("device").long("device").default_value("auto").help("Inference device supported by the model"))
                .arg(Arg::new("model-dir").long("model-dir").help("Existing speech-model directory")))
            .subcommand(Command::new("status").about("Inspect the last durable checkpoint without recording").arg(Arg::new("directory").required(true)))
            .subcommand(Command::new("recover").about("Recover audio from an interrupted, unowned session").arg(Arg::new("directory").required(true)))
            .subcommand(Command::new("transcribe").about("Transcribe saved meeting audio without opening devices")
                .after_help("Repairs an interrupted, unowned session automatically. Uses the shared model preference and final recognition profile. A successful run atomically replaces transcript.json; errors and cancellation retain any existing transcript and saved audio. --json prints session events. Ctrl-C cancels immediately.")
                .arg(Arg::new("directory").required(true))
                .arg(Arg::new("model").long("model").help("Override the shared speech-model preference"))
                .arg(Arg::new("device").long("device").default_value("auto").help("Inference device supported by the model"))
                .arg(Arg::new("model-dir").long("model-dir").help("Existing speech-model directory"))))
        .subcommand(Command::new("stop").about("Finish the meeting being recorded and print its transcript path")
            .after_help("Run it from another terminal, a script or an agent. It equals one Ctrl-C in the recording terminal, then waits for pending transcription. Exits with an error when no meeting is being recorded. Interrupting the wait does not affect the meeting.")
            .arg(Arg::new("no-wait").long("no-wait").action(ArgAction::SetTrue).help("Return after requesting the stop and print the session directory")))
        .subcommand(Command::new("export").about("Export a completed transcript without transcribing again")
            .after_help("Examples:\n  fscript export meeting.json\n  fscript export meeting.json --format srt\n  fscript media.wav --stream --json | fscript export - --format plain")
            .arg(Arg::new("input").required(true).help("Complete fscript JSON/JSONL file, or - for stdin"))
            .arg(Arg::new("destination").help("Output file or directory; - writes to stdout"))
            .arg(Arg::new("output").long("output").short('o').conflicts_with("destination").help("Explicit output file or directory"))
            .arg(Arg::new("stdout").long("stdout").action(ArgAction::SetTrue).conflicts_with_all(["output","destination"]).help("Print the export without saving"))
            .arg(Arg::new("copy").long("copy").action(ArgAction::SetTrue).conflicts_with_all(["output", "destination", "paste"]).help("Copy the rendered text instead of saving another file"))
            .arg(Arg::new("paste").long("paste").action(ArgAction::SetTrue).requires("target-pid").conflicts_with_all(["output", "destination"]).help("Copy and paste into an explicit target app; requires macOS Accessibility permission"))
            .arg(Arg::new("target-pid").long("target-pid").requires("paste").value_parser(clap::value_parser!(i32).range(1..)).help("Process ID of the application receiving paste"))
            .arg(Arg::new("format").long("format").default_value("text").value_parser(["text","plain","compact","speakers","srt","vtt","json","markdown"]).help("Completed document format; text includes timestamps")))
        .subcommand(Command::new("models").about("Inspect models and the shared saved preference")
            .subcommand(Command::new("get").about("Show the effective model and preference sources"))
            .subcommand(Command::new("set").about("Save a predefined model or alias").arg(Arg::new("name").required(true)))
            .subcommand(Command::new("reset").about("Clear the saved preference; leave cached models untouched")))
        .subcommand(Command::new("notes").about("Create notes using an installed headless agent")
            .after_help("Examples:\n  fscript notes meeting.txt\n  fscript notes meeting.json --agent claude\n  fscript media.wav --stream --json | fscript notes -\n  fscript notes meeting.txt --stdout --json")
            .arg(Arg::new("input").required(true).help("UTF-8 transcript file, fscript JSON/JSONL, or - for stdin"))
            .arg(Arg::new("destination").help("Notes file or directory; - writes notes to stdout"))
            .arg(Arg::new("output").long("output").short('o').conflicts_with("destination").help("Explicit notes file or directory"))
            .arg(Arg::new("stdout").long("stdout").action(ArgAction::SetTrue).conflicts_with_all(["output", "destination"]).help("Print notes without saving a file"))
            .arg(Arg::new("template").long("template").value_parser(["meeting", "technical", "lecture", "interview", "business"]).conflicts_with("title").help("Select the emphasis for generated notes"))
            .arg(Arg::new("title").long("title").action(ArgAction::SetTrue).conflicts_with_all(["output", "destination"]).help("Print a short meeting title from transcript excerpts without saving notes"))
            .arg(Arg::new("agent").long("agent").help("codex, claude, omp, auto, or a saved custom command"))
            .arg(Arg::new("model").long("model").help("Override the built-in agent's language model"))
            .arg(Arg::new("input-format").long("input-format").default_value("auto").value_parser(["auto", "text", "json", "jsonl"]).help("Transcript input format"))
            .arg(Arg::new("timeout").long("timeout").default_value("300").help("Agent execution timeout in seconds")))
        .subcommand(Command::new("agents").about("Inspect or choose headless note agents")
            .subcommand(Command::new("set").about("Save the default agent; auto restores automatic detection").arg(Arg::new("name").required(true)))
            .subcommand(Command::new("add").about("Save a custom stdin-to-Markdown command")
                .after_help("Example: fscript agents add local -- /absolute/path/to/agent --non-interactive")
                .arg(Arg::new("name").required(true)).arg(Arg::new("command").required(true).last(true).num_args(1..)))
            .subcommand(Command::new("remove").about("Remove a saved custom command").arg(Arg::new("name").required(true)))
            .subcommand(Command::new("reset").about("Reset note-agent settings; leave models and agent logins untouched")))
}

fn matches(raw: &[String]) -> std::result::Result<ArgMatches, clap::Error> {
    let parsed = command()
        .try_get_matches_from(std::iter::once("fscript".to_owned()).chain(raw.iter().cloned()))?;
    if let Some(("calendar", values)) = parsed.subcommand() {
        if values.subcommand_name().is_some()
            && ["start", "end"].into_iter().any(|name| {
                values.value_source(name) == Some(clap::parser::ValueSource::CommandLine)
            })
        {
            return Err(clap::Error::raw(clap::error::ErrorKind::ArgumentConflict,"calendar --start/--end cannot be combined with a subcommand; match takes its own positional interval"));
        }
    }
    if let Some(("meeting", values)) = parsed.subcommand() {
        if values.subcommand_name().is_some() {
            if let Some(name) = [
                "duration",
                "control",
                "output-dir",
                "model",
                "device",
                "model-dir",
            ]
            .into_iter()
            .find(|name| values.value_source(name) == Some(clap::parser::ValueSource::CommandLine))
            {
                return Err(clap::Error::raw(clap::error::ErrorKind::ArgumentConflict,
                    format!("meeting --{name} cannot be combined with a subcommand; put speech-model options after transcribe")));
            }
        }
    }
    Ok(parsed)
}

pub(crate) fn needs_supervision(raw: &[String]) -> bool {
    matches(raw).is_ok_and(|matches| {
        (matches!(
            matches.subcommand_name(),
            Some("batch" | "ask" | "notes" | "record" | "calendar" | "play")
        ) || matches.subcommand().is_some_and(|(name, values)| {
            (name == "meeting"
                && matches!(
                    values.subcommand_name(),
                    None | Some("transcribe" | "watch")
                ))
                || (name == "export" && (values.get_flag("copy") || values.get_flag("paste")))
                || (name == "permissions" && values.get_one::<String>("request").is_some())
                || (name == "calls" && values.get_flag("watch"))
        })) && !matches.get_flag("manual")
    })
}

pub(crate) fn finish_on_interrupt(raw: &[String]) -> bool {
    matches(raw).is_ok_and(|matches| {
        matches.subcommand().is_some_and(|(name, values)| {
            (name == "record"
                && !values.get_flag("control")
                && values.get_one::<String>("hotkey").is_none())
                || (name == "meeting"
                    && values.subcommand_name().is_none()
                    && !values.get_flag("control"))
        })
    })
}

pub(crate) fn run(raw: Vec<String>) -> Result<()> {
    let matches = match matches(&raw) {
        Ok(matches) => matches,
        Err(error)
            if matches!(
                error.kind(),
                clap::error::ErrorKind::DisplayHelp
                    | clap::error::ErrorKind::DisplayVersion
                    | clap::error::ErrorKind::DisplayHelpOnMissingArgumentOrSubcommand
            ) =>
        {
            return crate::delivery::write_stdout(
                &mut std::io::stdout().lock(),
                format_args!("{error}"),
            );
        }
        Err(error) => bail!("{}", error.to_string().trim_start_matches("error: ")),
    };
    let _scope = crate::diagnostics::Scope::enter(matches.get_flag("quiet"));
    if matches.get_flag("manual") {
        return print(&crate::cli::manual());
    }
    if matches.get_flag("man-page") {
        return print(include_str!("../docs/fscript.1"));
    }
    let json = matches.get_flag("json");
    match matches.subcommand() {
        Some(("updates", _)) => print(&crate::updates::run(json)?),
        Some(("storage", values)) => print(&crate::library::storage::run(values, json)?),
        Some(("batch", values)) => print(&crate::library::batch::run(values, json)?),
        Some(("vocabulary", values)) => print(&crate::vocabulary::run(values, json)?),
        Some(("desktop", values)) => print(&crate::desktop::run(values, json)?),
        Some(("ask", values)) => print(&crate::library::memory::ask(values, json)?),
        Some(("play", values)) => crate::playback::run(values, json),
        Some(("library", values)) => print(&crate::library::list(values, json)?),
        Some(("review", values)) => print(&crate::library::review(values, json)?),
        Some(("calendar", values)) => {
            use crate::calendar::Action;
            let (action, values) = match values.subcommand() {
                Some(("status", nested)) => (Action::Status, nested),
                Some(("connect", nested)) => (Action::Connect, nested),
                Some(("disconnect", nested)) => (Action::Disconnect, nested),
                Some(("match", nested)) => (Action::Match, nested),
                _ => (Action::List, values),
            };
            let (start, end) = if matches!(action, Action::List | Action::Match) {
                (
                    values.get_one::<String>("start").map(String::as_str),
                    values.get_one::<String>("end").map(String::as_str),
                )
            } else {
                (None, None)
            };
            crate::calendar::run(action, start, end, json)
        }
        Some(("calls", values)) => crate::calls::run(
            values.get_flag("watch"),
            values.get_one::<String>("duration").map(String::as_str),
            json,
        ),
        Some(("stop", values)) => crate::meetings::stop(!values.get_flag("no-wait"), json),
        Some(("permissions", values)) => {
            let access =
                crate::clipboard::paste_access(values.get_one::<String>("request").is_some())?;
            if json {
                print(&format!(
                    "{}\n",
                    serde_json::to_string_pretty(&serde_json::json!({"version":1,"paste":access}))?
                ))
            } else if !access.supported {
                print("Automatic paste: unsupported on this platform.\n")
            } else if access.granted {
                print("Automatic paste: allowed for this process.\n")
            } else {
                print("Automatic paste: not allowed for this process. Text can still be copied.\nUse fscript permissions --request paste to ask macOS for access. If Settings is already enabled, its entry may refer to a different build.\n")
            }
        }
        Some(("skill", values)) => {
            let content = include_str!("../skills/fast-transcript/SKILL.md");
            let path = if values.subcommand_name() == Some("path") {
                let directory = std::env::var_os("FSCRIPT_SKILL_DIR")
                    .map(PathBuf::from)
                    .unwrap_or_else(|| {
                        crate::settings::config_directory().join("skills/fast-transcript")
                    });
                let target = directory.join("SKILL.md");
                if std::fs::read_to_string(&target).ok().as_deref() != Some(content) {
                    crate::delivery::write_output_file(
                        content.strip_suffix('\n').unwrap_or(content),
                        &target,
                    )?;
                }
                Some(std::path::absolute(target)?)
            } else {
                None
            };
            if json {
                print(&format!(
                    "{}\n",
                    serde_json::to_string_pretty(
                        &serde_json::json!({"version":1,"name":"fast-transcript","content":content,"path":path})
                    )?
                ))
            } else if let Some(path) = path {
                print(&format!("{}\n", path.display()))
            } else {
                print(content)
            }
        }
        Some(("notes", values)) => {
            let timeout: f64 = values
                .get_one::<String>("timeout")
                .unwrap()
                .parse()
                .context("--timeout requires positive finite seconds")?;
            if !timeout.is_finite() || timeout <= 0.0 {
                bail!("--timeout must be positive finite seconds");
            }
            let destination = values
                .get_one::<String>("output")
                .or(values.get_one::<String>("destination"));
            let title = values.get_flag("title");
            let stdout =
                title || values.get_flag("stdout") || destination.is_some_and(|path| path == "-");
            let format = match values
                .get_one::<String>("input-format")
                .map(String::as_str)
                .unwrap()
            {
                "text" => crate::notes_input::InputFormat::Text,
                "json" => crate::notes_input::InputFormat::Json,
                "jsonl" => crate::notes_input::InputFormat::Jsonl,
                _ => crate::notes_input::InputFormat::Auto,
            };
            let result = crate::notes::generate(crate::notes::NotesOptions {
                input: values.get_one::<String>("input").unwrap().clone(),
                format,
                title,
                template: values.get_one::<String>("template").cloned(),
                agent: values.get_one::<String>("agent").cloned(),
                model: values.get_one::<String>("model").cloned(),
                output: destination
                    .filter(|path| path.as_str() != "-")
                    .map(PathBuf::from),
                stdout,
                timeout: std::time::Duration::try_from_secs_f64(timeout)
                    .context("--timeout is outside the supported duration range")?,
            })?;
            crate::notes::emit(&result, json)
        }
        Some(("meeting", values)) if values.subcommand_name() == Some("auto") => {
            let values = values.subcommand_matches("auto").unwrap();
            crate::meeting_watch::preference(values.get_one::<String>("action").unwrap(), json)
        }
        Some(("meeting", values)) if values.subcommand_name() == Some("watch") => {
            let values = values.subcommand_matches("watch").unwrap();
            let duration = values
                .get_one::<String>("duration")
                .map(|value| -> Result<_> {
                    let seconds: f64 = value
                        .parse()
                        .context("--duration requires positive finite seconds")?;
                    if !seconds.is_finite() || seconds <= 0.0 {
                        bail!("--duration requires positive finite seconds");
                    }
                    std::time::Duration::try_from_secs_f64(seconds)
                        .context("--duration is too large")
                })
                .transpose()?;
            let mut arguments = vec![
                "--output-dir".to_owned(),
                std::path::absolute(values.get_one::<String>("output-dir").unwrap())?
                    .to_string_lossy()
                    .into_owned(),
            ];
            if matches.get_flag("quiet") {
                arguments.push("--quiet".to_owned());
            }
            for name in ["model", "device", "model-dir"] {
                if let Some(value) = values.get_one::<String>(name) {
                    arguments.extend([format!("--{name}"), value.clone()]);
                }
            }
            crate::meeting_watch::run(crate::meeting_watch::Options {
                control: values.get_flag("control"),
                json,
                duration,
                meeting_arguments: arguments,
            })
        }
        Some(("meeting", values)) if values.subcommand_name() == Some("transcribe") => {
            let values = values.subcommand_matches("transcribe").unwrap();
            crate::meetings::run(crate::meetings::Options {
                args: speech_args(values, true)?,
                control: false,
                json,
                duration: None,
                output_directory: PathBuf::new(),
                saved_directory: Some(std::path::absolute(
                    values.get_one::<String>("directory").unwrap(),
                )?),
            })
        }
        Some(("meeting", values)) if values.subcommand_name().is_some() => {
            let (action, values) = values.subcommand().unwrap();
            let directory = std::path::Path::new(values.get_one::<String>("directory").unwrap());
            let manifest = if action == "recover" {
                crate::meeting_store::recover(directory)?
            } else {
                crate::meeting_store::inspect(directory)?
            };
            if json {
                print(&format!("{}\n", serde_json::to_string_pretty(&manifest)?))
            } else {
                print(&format!(
                    "Meeting: {}\nState: {:?}\nMicrophone: {:.2}s\nSystem: {:.2}s\n",
                    directory.display(),
                    manifest.state,
                    manifest.track_frames[0] as f64 / 16000.0,
                    manifest.track_frames[1] as f64 / 16000.0
                ))
            }
        }
        Some((name @ ("record" | "meeting"), values)) => {
            let duration = values
                .get_one::<String>("duration")
                .map(|value| {
                    let seconds = value
                        .parse::<f64>()
                        .context("--duration requires positive finite seconds")?;
                    if !seconds.is_finite() || seconds <= 0.0 {
                        bail!("--duration requires positive finite seconds");
                    }
                    std::time::Duration::try_from_secs_f64(seconds)
                        .context("--duration is outside the supported range")
                })
                .transpose()?;
            let args = speech_args(values, name == "meeting")?;
            if name == "meeting" {
                return crate::meetings::run(crate::meetings::Options {
                    args,
                    control: values.get_flag("control"),
                    json,
                    duration,
                    saved_directory: None,
                    output_directory: std::path::absolute(
                        values.get_one::<String>("output-dir").unwrap(),
                    )?,
                });
            }
            crate::recording::run(crate::recording::Options {
                args,
                control: values.get_flag("control"),
                defer_model: values.get_flag("defer-model"),
                warm_on_start: values.get_flag("warm-on-start"),
                hotkey: values.get_one::<String>("hotkey").cloned(),
                json,
                duration,
                output_directory: values.get_one::<String>("output-dir").map(PathBuf::from),
            })
        }
        Some(("agents", values)) => run_agents(values, json),
        Some(("models", values)) => run_models(values, json),
        Some(("export", values)) => crate::export::run(
            values.get_one::<String>("input").unwrap(),
            values
                .get_one::<String>("output")
                .or(values.get_one::<String>("destination"))
                .map(String::as_str),
            values.get_flag("stdout"),
            values.get_one::<String>("format").unwrap(),
            json,
            values.get_flag("copy"),
            values.get_one::<i32>("target-pid").copied(),
        ),
        _ => print(&crate::cli::usage()),
    }
}

pub(crate) fn usage_summary() -> String {
    let command = command();
    let mut lines = vec!["Actions (run fscript ACTION --help for details):".to_owned()];
    for action in command.get_subcommands() {
        lines.push(format!(
            "  {:<25} {}",
            action.get_name(),
            action
                .get_about()
                .map(ToString::to_string)
                .unwrap_or_default()
        ));
    }
    lines.push("  Use an explicit path, such as ./notes, for files named after actions.".into());
    lines.join("\n")
}

fn run_models(matches: &ArgMatches, json: bool) -> Result<()> {
    let store = crate::settings::DefaultModelStore::configured();
    let (operation, values) = matches.subcommand().unwrap_or(("list", matches));
    match operation {
        "set" => {
            let model = store.save(values.get_one::<String>("name").unwrap())?;
            eprintln!("Default model: {model}");
        }
        "reset" => {
            store.reset()?;
            eprintln!("Saved default model reset.");
        }
        "list" | "get" => {}
        _ => unreachable!("clap validates model commands"),
    }
    let saved = store.load()?;
    let environment = std::env::var("FSCRIPT_MODEL_URL").ok();
    let effective = environment
        .as_deref()
        .or(saved.as_deref())
        .unwrap_or("parakeet-v3-int8");
    if json {
        print(&format!(
            "{}\n",
            serde_json::to_string_pretty(&serde_json::json!({
                "version": 1, "saved_default": saved, "environment_override": environment,
                "effective_model": effective, "models": crate::model_catalog::MODELS,
            }))?
        ))
    } else if operation == "list" {
        print(&format!(
            "{}\n\nEffective model: {effective}\n",
            crate::model_catalog::list_models()
        ))
    } else if operation == "get" {
        print(&format!("{effective}\n"))
    } else {
        Ok(())
    }
}

fn print(text: &str) -> Result<()> {
    crate::delivery::write_stdout(&mut std::io::stdout().lock(), format_args!("{text}"))
}

fn run_agents(matches: &ArgMatches, json: bool) -> Result<()> {
    let store = crate::agents::AgentStore::configured();
    let (operation, values) = matches.subcommand().unwrap_or(("list", matches));
    if operation == "reset" {
        store.reset()?;
        if json {
            return print("{\"version\":1,\"reset\":true}\n");
        }
        eprintln!("Agent settings reset.");
        return Ok(());
    }
    let mut settings = store.load()?;
    match operation {
        "set" => {
            let name = values.get_one::<String>("name").unwrap();
            if name == "auto" {
                settings.default_agent = None;
            } else {
                settings.require_name(name)?;
                settings.default_agent = Some(name.clone());
            }
            store.save(&settings)?;
            eprintln!("Default notes agent: {name}");
        }
        "add" => {
            let name = values.get_one::<String>("name").unwrap();
            crate::agents::validate_custom_name(name)?;
            let mut command = values.get_many::<String>("command").unwrap().cloned();
            let mut program = command.next().unwrap();
            if std::path::Path::new(&program).components().count() > 1 {
                program = std::path::absolute(program)?.to_string_lossy().into_owned();
            }
            settings.commands.insert(
                name.clone(),
                crate::agents::CustomCommand {
                    program,
                    args: command.collect(),
                },
            );
            store.save(&settings)?;
            eprintln!("Saved agent {name}");
        }
        "remove" => {
            let name = values.get_one::<String>("name").unwrap();
            if settings.commands.remove(name).is_none() {
                bail!("no custom agent {name:?}; built-in agents cannot be removed");
            }
            if settings.default_agent.as_ref() == Some(name) {
                settings.default_agent = None;
            }
            store.save(&settings)?;
            eprintln!("Removed agent {name}");
        }
        "list" => {}
        _ => unreachable!("clap validates agent commands"),
    }
    let agents = crate::agents::inventory(&settings);
    let default = settings.default_agent.clone().or_else(|| {
        agents
            .iter()
            .find(|agent| agent.kind == "builtin" && agent.available)
            .map(|agent| agent.name.clone())
    });
    if json {
        return print(&format!(
            "{}\n",
            serde_json::to_string_pretty(
                &serde_json::json!({"version":1,"saved_default":settings.default_agent,"default_agent":default,"agents":agents})
            )?
        ));
    }
    if operation == "list" {
        let mut text = String::from("NAME             AVAILABLE  EXECUTABLE\n");
        for agent in agents {
            let mark = if default.as_ref() == Some(&agent.name) {
                " *"
            } else {
                ""
            };
            text.push_str(&format!(
                "{:<16} {:<10} {}\n",
                format!("{}{mark}", agent.name),
                if agent.available { "yes" } else { "no" },
                agent
                    .executable
                    .map_or(agent.program, |path| path.display().to_string())
            ));
        }
        text.push_str("\n* default agent; availability does not verify login.\n");
        print(&text)?;
    }
    Ok(())
}

// One model-selection path for microphone, live meetings, and saved meetings.
fn speech_args(values: &ArgMatches, streaming: bool) -> Result<crate::types::CliArgs> {
    let mut args = vec!["microphone".into(), "--text=plain".into()];
    for name in ["model", "device", "model-dir"] {
        if let Some(value) = values.get_one::<String>(name) {
            args.extend([format!("--{name}"), value.clone()]);
        }
    }
    if streaming {
        args.extend(["--stream".into(), "--no-diarization".into()]);
    }
    crate::cli::parse_args_with_default_model(&args, crate::settings::default_model_selection)
}
