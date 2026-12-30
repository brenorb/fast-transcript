//! One CPU model per process, using the same line protocol as the SDK workers.
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;
use tinyasr::{DEFAULT_BEAM, Models, SAMPLE_RATE, Transcription};

#[derive(Deserialize)]
struct Request {
    audio_path: PathBuf,
}

#[derive(Serialize)]
struct Span {
    text: String,
    start: f32,
    end: f32,
}

fn audio(path: &Path) -> Result<Vec<f32>, String> {
    let mut wav = hound::WavReader::open(path).map_err(|e| e.to_string())?;
    let spec = wav.spec();
    if spec.channels != 1
        || spec.sample_rate != SAMPLE_RATE
        || spec.bits_per_sample != 16
        || spec.sample_format != hound::SampleFormat::Int
    {
        return Err("TinyASR expects 16 kHz mono signed PCM16".into());
    }
    wav.samples::<i16>()
        .map(|v| v.map(|s| s as f32 / 32768.0).map_err(|e| e.to_string()))
        .collect()
}

fn send(value: serde_json::Value) -> io::Result<()> {
    let mut out = io::stdout().lock();
    writeln!(out, "{value}")?;
    out.flush()
}

fn run() -> Result<(), String> {
    let mut args = std::env::args().skip(1);
    let root = PathBuf::from(args.next().ok_or("missing TinyASR directory")?);
    let lang = args.next().ok_or("missing TinyASR language")?;
    let started = Instant::now();
    let mut models = Models::load_file(root.join("en-es-it-pt.tzf"), root.join("silero_vad.onnx"))?;
    if !models.langs().contains(&lang.as_str()) {
        return Err(format!("unsupported TinyASR language: {lang}"));
    }
    models.set_threads(4);
    send(json!({"ready":true, "device":"cpu", "model_dir":root,
                "load_seconds":started.elapsed().as_secs_f64()}))
    .map_err(|e| e.to_string())?;
    for line in io::stdin().lock().lines() {
        let request: Request =
            serde_json::from_str(&line.map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        let samples = audio(&request.audio_path)?;
        let mut decoder = Transcription::new(&models, &lang, DEFAULT_BEAM)?;
        decoder.push(&samples);
        decoder.finish();
        let mut segments: Vec<Span> = Vec::new();
        let duration = samples.len() as f32 / SAMPLE_RATE as f32;
        for word in decoder.flatten() {
            let start = word.start.clamp(0.0, duration);
            let end = word.end.clamp(start, duration);
            if word.join
                && let Some(last) = segments.last_mut()
            {
                last.text.push_str(&word.text);
                last.end = last.end.max(end);
            } else {
                segments.push(Span {
                    text: word.text,
                    start,
                    end,
                });
            }
        }
        let text = segments
            .iter()
            .map(|s| s.text.as_str())
            .collect::<Vec<_>>()
            .join(" ");
        send(json!({"text":text,"segments":segments})).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn main() {
    if let Err(error) = run() {
        let _ = send(json!({"error":error}));
        std::process::exit(1);
    }
}
