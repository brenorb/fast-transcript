//! Harness integration, not copied from Hex. Gain is disabled to isolate cuts.
#[derive(Clone, Copy, PartialEq)]
pub enum MeetingSource {
    Microphone,
    System,
}
pub const NO_AUDIO_YET: u64 = u64::MAX;
mod chunk_level {
    #[derive(Default)]
    pub struct TrackLevel;
    impl TrackLevel {
        pub fn hear(&mut self, _: &[f32]) {}
        pub fn gain(&self) -> f32 {
            1.0
        }
    }
    pub fn silent(samples: &[f32]) -> bool {
        samples.iter().all(|v| *v == 0.)
    }
    pub fn raise(_: &mut [f32], _: f32) {}
}
pub mod transcript;
