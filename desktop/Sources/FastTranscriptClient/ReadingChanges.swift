import Foundation

/// Array edits produced by Rust; no attribution, merging or paragraph policy.
public struct ReadingChanges: Decodable, Sendable {
    public let version: Int
    public let base_revision: UInt64
    public let revision: UInt64
    public let segments: Splice
    public let paragraphs: Splice

    public struct Splice: Decodable, Sendable {
        public let start: Int
        public let delete: Int
        public let insert: [TranscriptSegment]

        func applying(to previous: [TranscriptSegment]) throws -> [TranscriptSegment] {
            guard start >= 0, start <= previous.count, delete >= 0,
                  delete <= previous.count - start,
                  insert.allSatisfy({ $0.start_s.isFinite && $0.end_s.isFinite && $0.start_s >= 0 && $0.end_s > $0.start_s && !$0.text.isEmpty }) else {
                throw ClientError("Invalid reading-view edit.")
            }
            var result = previous
            result.replaceSubrange(start..<(start + delete), with: insert)
            return result
        }
    }
}

struct ReadingState {
    private(set) var revision: UInt64 = 0
    private(set) var view = Conversation(text: "", segments: [], paragraphs: [])

    mutating func apply(_ changes: ReadingChanges) throws {
        guard changes.version == 1, changes.base_revision == revision,
              changes.revision >= revision else { throw ClientError("Unsupported or out-of-order reading changes.") }
        let segments = try changes.segments.applying(to: view.segments)
        let paragraphs = try changes.paragraphs.applying(to: view.readingParagraphs)
        let next = Conversation(text: paragraphs.map(\.text).joined(separator: "\n\n"), segments: segments, paragraphs: paragraphs)
        guard changes.revision > revision || next == view else { throw ClientError("Reading changes did not advance their revision.") }
        view = next
        revision = changes.revision
    }
}
