//! Experimental boundary oracle; no model, capture, network or dependencies.
#![allow(dead_code)]
#[path = "../shim/mod.rs"]
pub mod meeting;
#[path = "../vendor/hex/src/transcription/pause_segmenter.rs"]
pub mod pause_segmenter;
mod transcription {
    pub use crate::pause_segmenter;
}
pub use meeting::MeetingSource;
pub use meeting::transcript::{ChunkCuts, Cut};
#[cfg(feature = "hybrid")]
pub use meeting::transcript::{Hint, HybridHints};
