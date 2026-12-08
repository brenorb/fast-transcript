use super::{MeetingSource, chunk_level};
const RATE: usize = 16_000;
const FRAME: usize = RATE / 50;
#[path = "../vendor/hex/src/meeting/transcript/chunker.rs"]
mod chunker;

#[cfg(feature = "hybrid")]
mod hybrid_chunker {
    include!(concat!(env!("OUT_DIR"), "/hybrid_chunker.rs"));
}

#[cfg(feature = "hybrid")]
#[derive(Clone, Debug, PartialEq)]
pub struct Hint {
    pub end_frame: u64,
    pub available_at_frame: u64,
}

/// Causal pause/valley hints. Hard cuts advance this detector's bounded state,
/// but never become hints; Stop/tail ownership belongs to the canonical schedule.
#[cfg(feature = "hybrid")]
pub struct HybridHints {
    chunker: hybrid_chunker::Chunker,
    available: u64,
    pub hints: Vec<Hint>,
}

#[cfg(feature = "hybrid")]
impl HybridHints {
    pub fn new(source: MeetingSource) -> Self {
        Self {
            chunker: hybrid_chunker::Chunker::new(source),
            available: 0,
            hints: Vec::new(),
        }
    }

    pub fn push(&mut self, samples: &[f32]) {
        self.available += samples.len() as u64;
        for cut in self.chunker.push(samples) {
            if cut.tail == 0 {
                self.hints.push(Hint {
                    end_frame: (cut.start + cut.samples.len()) as u64,
                    available_at_frame: self.available,
                });
            }
        }
    }
}

#[cfg(feature = "hybrid")]
pub fn plan_hints(samples: &[f32], source: MeetingSource, feed: usize) {
    let mut detector = HybridHints::new(source);
    for block in samples.chunks(feed) {
        detector.push(block);
    }
    for hint in detector.hints {
        println!(
            "{{\"end_frame\":{},\"available_at_frame\":{}}}",
            hint.end_frame, hint.available_at_frame
        );
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Cut {
    pub core_start_frame: u64,
    pub core_end_frame: u64,
    pub input_start_frame: u64,
    pub available_at_frame: u64,
    pub final_only: bool,
}

pub struct ChunkCuts {
    chunker: chunker::Chunker,
    core_start: usize,
    available: usize,
    finished: bool,
    pub cuts: Vec<Cut>,
}

impl ChunkCuts {
    pub fn new(source: MeetingSource) -> Self {
        Self {
            chunker: chunker::Chunker::new(source),
            core_start: 0,
            available: 0,
            finished: false,
            cuts: Vec::new(),
        }
    }

    fn record(&mut self, cut: chunker::Chunk, final_only: bool) {
        let end = cut.start + cut.samples.len();
        self.cuts.push(Cut {
            core_start_frame: self.core_start as u64,
            core_end_frame: end as u64,
            input_start_frame: cut.start as u64,
            available_at_frame: self.available as u64,
            final_only,
        });
        self.core_start = end;
    }

    pub fn push(&mut self, samples: &[f32]) {
        assert!(!self.finished);
        self.available += samples.len();
        for cut in self.chunker.push(samples) {
            self.record(cut, false);
        }
    }

    pub fn finish(&mut self, retain_short_tail: bool) {
        if self.finished {
            return;
        }
        self.finished = true;
        if let Some(cut) = self.chunker.finish() {
            self.record(cut, true);
        }
        if retain_short_tail && self.core_start < self.available {
            self.cuts.push(Cut {
                core_start_frame: self.core_start as u64,
                core_end_frame: self.available as u64,
                input_start_frame: self.core_start as u64,
                available_at_frame: self.available as u64,
                final_only: true,
            });
            self.core_start = self.available;
        }
    }
}

pub fn plan(samples: &[f32], source: MeetingSource, feed: usize) {
    let mut planner = ChunkCuts::new(source);
    for block in samples.chunks(feed) {
        planner.push(block);
    }
    planner.finish(false);
    for cut in planner.cuts {
        println!(
            "{{\"core_start_frame\":{},\"core_end_frame\":{},\"input_start_frame\":{},\"available_at_frame\":{},\"final_only\":{}}}",
            cut.core_start_frame,
            cut.core_end_frame,
            cut.input_start_frame,
            cut.available_at_frame,
            cut.final_only
        );
    }
}
