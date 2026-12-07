use super::{MeetingSource, chunk_level};
const RATE: usize = 16_000;
const FRAME: usize = RATE / 50;
#[path = "../vendor/hex/src/meeting/transcript/chunker.rs"]
mod chunker;

pub fn plan(samples: &[f32], source: MeetingSource, feed: usize) {
    let mut chunker = chunker::Chunker::new(source);
    let mut available = 0;
    let mut core_start = 0;
    for block in samples.chunks(feed) {
        available += block.len();
        for cut in chunker.push(block) {
            let end = cut.start + cut.samples.len();
            println!(
                "{{\"core_start_frame\":{core_start},\"core_end_frame\":{end},\"input_start_frame\":{},\"available_at_frame\":{available},\"final_only\":false}}",
                cut.start
            );
            core_start = end;
        }
    }
    if let Some(cut) = chunker.finish() {
        let end = cut.start + cut.samples.len();
        println!(
            "{{\"core_start_frame\":{core_start},\"core_end_frame\":{end},\"input_start_frame\":{},\"available_at_frame\":{available},\"final_only\":true}}",
            cut.start
        );
    }
}
