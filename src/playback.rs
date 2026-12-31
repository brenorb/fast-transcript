//! Render a bounded range of the original, aligned PCM tracks. No recognition or synthesis.
use crate::meeting_store::{self, State, Track};
use crate::SAMPLE_RATE;
use anyhow::{ensure, Context, Result};
use clap::{Arg, ArgAction, ArgMatches, Command};
use std::io::{Cursor, IsTerminal, Write};
use std::path::Path;

pub(crate) fn command() -> Command {
    Command::new("play")
        .about("Hear an excerpt of a saved meeting on macOS or pipe its WAV audio")
        .arg(Arg::new("directory").required(true))
        .arg(
            Arg::new("at")
                .long("at")
                .default_value("0")
                .help("Start time in seconds or HH:MM:SS"),
        )
        .arg(
            Arg::new("duration")
                .long("duration")
                .default_value("30")
                .help("Seconds of audio, up to 120"),
        )
        .arg(
            Arg::new("track")
                .long("track")
                .default_value("both")
                .value_parser(["both", "microphone", "system"]),
        )
        .arg(
            Arg::new("speed")
                .long("speed")
                .default_value("1")
                .value_parser(["0.75", "1", "1.25", "1.5", "2"])
                .conflicts_with("wav"),
        )
        .arg(
            Arg::new("wav")
                .long("wav")
                .action(ArgAction::SetTrue)
                .conflicts_with("json")
                .help("Write unmodified-speed WAV to stdout without playing it"),
        )
}

fn excerpt(dir: &Path, start: u64, frames: usize, source: &str) -> Result<Vec<u8>> {
    let manifest = meeting_store::inspect(dir)?;
    ensure!(
        manifest.state != State::Recording,
        "finish or recover this recording first"
    );
    let mut channels = [vec![], vec![]];
    for track in Track::ALL {
        if source != "both" && source != track.name() {
            continue;
        }
        let i = track.index();
        let n = manifest.track_frames[i]
            .saturating_sub(start)
            .min(frames as u64) as usize;
        if n > 0 {
            let info = dir.join(track.filename()).symlink_metadata()?;
            ensure!(info.is_file(), "expected a regular audio track");
            channels[i] = meeting_store::read_frames(dir, track, start, n)?;
            ensure!(
                channels[i].len() == n,
                "saved {} audio is truncated",
                track.name()
            );
        }
    }
    let count = channels[0].len().max(channels[1].len());
    ensure!(
        count > 0,
        "no retained audio at this position on the selected track"
    );
    let mut output = Cursor::new(Vec::with_capacity(count * 2 + 44));
    let spec = hound::WavSpec {
        channels: 1,
        sample_rate: SAMPLE_RATE as u32,
        bits_per_sample: 16,
        sample_format: hound::SampleFormat::Int,
    };
    let mut wav = hound::WavWriter::new(&mut output, spec)?;
    for i in 0..count {
        let sample = match (channels[0].get(i), channels[1].get(i)) {
            (Some(&a), Some(&b)) => ((i32::from(a) + i32::from(b)) / 2) as i16,
            (Some(&a), _) | (_, Some(&a)) => a,
            _ => unreachable!(),
        };
        wav.write_sample(sample)?;
    }
    wav.finalize()?;
    Ok(output.into_inner())
}

pub(crate) fn run(m: &ArgMatches, json: bool) -> Result<()> {
    let arg = |name: &str| m.get_one::<String>(name).unwrap().as_str();
    let at = crate::media_range::parse_time(arg("at"), "at")?;
    let duration = arg("duration").parse::<f64>()?;
    ensure!(
        (1.0 / SAMPLE_RATE as f64..=120.).contains(&duration),
        "duration must be positive and at most 120 seconds"
    );
    let wav = excerpt(
        Path::new(arg("directory")),
        (at * SAMPLE_RATE as f64).round() as u64,
        (duration * SAMPLE_RATE as f64).round() as usize,
        arg("track"),
    )?;
    if m.get_flag("wav") {
        ensure!(
            !std::io::stdout().is_terminal(),
            "pipe --wav to a file or player"
        );
        std::io::stdout().lock().write_all(&wav)?;
        return Ok(());
    }
    let mut tmp = tempfile::Builder::new().suffix(".wav").tempfile()?;
    tmp.write_all(&wav)?;
    let result = std::process::Command::new("/usr/bin/afplay")
        .arg("-r")
        .arg(arg("speed"))
        .arg(tmp.path())
        .status()
        .context("native playback requires macOS, or pipe --wav to an audio player")?;
    ensure!(
        result.success(),
        "audio player stopped before completing playback"
    );
    if json {
        crate::delivery::write_stdout(
            &mut std::io::stdout().lock(),
            format_args!(
                "{}\n",
                serde_json::json!({"start_s":at,"track":arg("track")})
            ),
        )?;
    }
    Ok(())
}
