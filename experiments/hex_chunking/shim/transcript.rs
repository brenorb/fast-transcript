use super::{MeetingSource, chunk_level};
const RATE: usize = 16_000;
const FRAME: usize = RATE / 50;
#[path = "../vendor/hex/src/meeting/transcript/chunker.rs"]
mod chunker;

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
