//! Presentation transport only. Rust's canonical projection owns reading policy.

use crate::types::{Conversation, TranscriptSegment};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Splice {
    pub start: usize,
    pub delete: usize,
    pub insert: Vec<TranscriptSegment>,
}

impl Splice {
    fn between(previous: &[TranscriptSegment], current: &[TranscriptSegment]) -> Self {
        let start = previous
            .iter()
            .zip(current)
            .take_while(|(a, b)| a == b)
            .count();
        let suffix = previous[start..]
            .iter()
            .rev()
            .zip(current[start..].iter().rev())
            .take_while(|(a, b)| a == b)
            .count();
        Self {
            start,
            delete: previous.len() - start - suffix,
            insert: current[start..current.len() - suffix].to_vec(),
        }
    }

    #[cfg(test)]
    fn apply(&self, previous: &mut Vec<TranscriptSegment>) {
        previous.splice(self.start..self.start + self.delete, self.insert.clone());
    }
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ReadingChanges {
    pub version: u32,
    pub base_revision: u64,
    pub revision: u64,
    pub segments: Splice,
    pub paragraphs: Splice,
}

impl ReadingChanges {
    pub fn between(
        base_revision: u64,
        revision: u64,
        previous: Option<&Conversation>,
        current: &Conversation,
    ) -> Self {
        Self {
            version: 1,
            base_revision,
            revision,
            segments: Splice::between(previous.map_or(&[], |v| &v.segments), &current.segments),
            paragraphs: Splice::between(
                previous.map_or(&[], |v| &v.paragraphs),
                &current.paragraphs,
            ),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cue(n: u64) -> TranscriptSegment {
        TranscriptSegment {
            start_s: n as f64,
            end_s: n as f64 + 1.,
            text: format!("Olá é 漢 ✍️ {n}"),
            speaker: Some(format!("Speaker {}", n % 3 + 1)),
        }
    }

    #[test]
    fn randomized_splices_preserve_unchanged_prefix_suffix_and_reconstruct_reading() {
        let mut previous = Vec::new();
        let mut seed = 581u64;
        for revision in 0..2000 {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            let mut current = previous.clone();
            let first = seed as usize % (current.len() + 1);
            let count = (seed.rotate_left(11) as usize % 4).min(current.len() - first);
            current.splice(
                first..first + count,
                (0..seed % 4).map(|i| cue(revision + i)),
            );
            let splice = Splice::between(&previous, &current);
            assert_eq!(&previous[..splice.start], &current[..splice.start]);
            let suffix = previous.len() - splice.start - splice.delete;
            assert_eq!(
                &previous[previous.len() - suffix..],
                &current[current.len() - suffix..]
            );
            splice.apply(&mut previous);
            assert_eq!(previous, current);
        }
    }
}
