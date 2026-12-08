//! Device/model-free executable around the pinned, unmodified Hex chunker.
//! Input is raw 16-kHz mono PCM16; output contains causal cut decisions only.
#![allow(dead_code)]

#[path = "vendor/hex/src/transcription/pause_segmenter.rs"]
pub mod pause_segmenter;
mod transcription {
    pub use crate::pause_segmenter;
}
#[path = "shim/mod.rs"]
mod meeting;

fn main() {
    let args: Vec<_> = std::env::args().collect();
    assert!(args.len() == 4, "oracle PCM SOURCE FEED_FRAMES");
    let bytes = std::fs::read(&args[1]).unwrap();
    assert!(bytes.len().is_multiple_of(2), "incomplete PCM16 sample");
    let samples: Vec<f32> = bytes
        .chunks_exact(2)
        .map(|b| i16::from_le_bytes([b[0], b[1]]) as f32 / i16::MAX as f32)
        .collect();
    let source = match args[2].as_str() {
        "microphone" => meeting::MeetingSource::Microphone,
        "system" => meeting::MeetingSource::System,
        _ => panic!("unknown source"),
    };
    let feed: usize = args[3].parse().unwrap();
    assert!(feed > 0);
    #[cfg(not(feature = "hybrid"))]
    meeting::transcript::plan(&samples, source, feed);
    #[cfg(feature = "hybrid")]
    meeting::transcript::plan_hints(&samples, source, feed);
}
