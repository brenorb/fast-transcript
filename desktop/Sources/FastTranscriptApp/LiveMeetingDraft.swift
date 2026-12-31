import FastTranscriptClient
import SwiftUI

/// Color is a reading hint. Always display the engine's latest words, even
/// when a correction reaches back into text that previously looked stable.
struct LiveMeetingDraft {
    private var previous: [TranscriptSegment] = []
    private var grayWords = 0
    private(set) var grayByParagraph: [Int: [Bool]] = [:]

    mutating func update(segments: [TranscriptSegment], paragraphs: [TranscriptSegment], through: Double?) {
        // Compare both hypotheses at the same audio boundary. Paragraph and
        // speaker changes alone must never count as another recognition.
        let boundary = through ?? (segments.last?.start_s ?? 0)
        func tail(_ input: [TranscriptSegment]) -> [TranscriptSegment] {
            // Simultaneous speakers are sorted by start time, not end time.
            Array(input.drop(while: { $0.end_s <= boundary }))
        }
        func words(_ input: [TranscriptSegment]) -> [Substring] {
            input.flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
        }
        let old = tail(previous)
        let current = tail(segments)
        let before = words(old)
        let after = words(current)
        let agreement = zip(before, after).prefix { $0 == $1 }.count
        let advanced = (current.map(\.end_s).max() ?? 0) > (old.map(\.end_s).max() ?? 0)
        let stable = advanced ? agreement : min(agreement, max(0, before.count - grayWords))
        grayWords = after.count - stable
        previous = current

        // Rust groups the same words into paragraphs. Count back from the
        // end so a paragraph split doesn't reset the color of earlier words.
        grayByParagraph = [:]
        var colors = current.flatMap { cue in
            cue.text.split(whereSeparator: \.isWhitespace).map { _ in cue.end_s > boundary }
        }.suffix(grayWords)
        for index in paragraphs.indices.reversed() {
            guard !colors.isEmpty else { break }
            let count = paragraphs[index].text.split(whereSeparator: \.isWhitespace).count
            let suffix = colors.suffix(count)
            if suffix.contains(true) { grayByParagraph[index] = Array(suffix) }
            colors = colors.dropLast(suffix.count)
        }
    }

    func styled(_ text: String, at index: Int) -> AttributedString {
        guard let colors = grayByParagraph[index] else { return AttributedString(text) }
        let words = text.split(whereSeparator: \.isWhitespace).suffix(colors.count)
        var result = AttributedString()
        var start = text.startIndex
        var gray = false
        func append(until end: String.Index) {
            var part = AttributedString(text[start..<end])
            if gray { part.foregroundColor = Color(nsColor: .secondaryLabelColor) }
            result.append(part)
            start = end
        }
        for (word, color) in zip(words, colors) where color != gray {
            append(until: word.startIndex)
            gray = color
        }
        append(until: text.endIndex)
        return result
    }
}
