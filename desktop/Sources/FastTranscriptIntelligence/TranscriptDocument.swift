import Foundation

public struct TranscriptPassage: Identifiable, Equatable, Sendable {
    public let id: Int
    public let text: String
    public let label: String

    public init(id: Int, text: String, label: String) {
        self.id = id; self.text = text; self.label = label
    }

    public var reference: String { "T\(id + 1)" }

    public func ranges(of query: String) -> [Range<String.Index>] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        var result: [Range<String.Index>] = []
        var start = text.startIndex
        while start < text.endIndex,
              let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
            result.append(range)
            start = range.upperBound
        }
        return result
    }
}

public struct TranscriptContext: Sendable {
    public let passages: [TranscriptPassage]
    public let totalPassages: Int
    public var isPartial: Bool { passages.count < totalPassages }
    public var text: String {
        passages.map { "[\($0.reference)] \($0.label)\n\($0.text)" }.joined(separator: "\n\n")
    }
}

public struct TranscriptDocument: Equatable, Sendable {
    public let passages: [TranscriptPassage]

    public init(passages: [TranscriptPassage]) { self.passages = passages }

    /// Display-sized excerpts only. The authoritative transcript stays unchanged.
    public init(text: String) {
        self.passages = Self.chunks(text).enumerated().map {
            TranscriptPassage(id: $0.offset, text: $0.element, label: "Passage \($0.offset + 1)")
        }
    }

    public static func chunks(_ text: String, limit: Int = 1200) -> [String] {
        // Bound even an unbroken ASR token so a single passage cannot exceed context.
        var chunks: [String] = []
        for line in text.components(separatedBy: .newlines) {
            var chunk = ""
            for word in line.split(whereSeparator: { $0.isWhitespace }) {
                if chunk.count + word.count + 1 > max(1, limit), !chunk.isEmpty {
                    chunks.append(chunk); chunk = ""
                }
                var remainder = String(word)
                while remainder.count > max(1, limit) {
                    chunks.append(String(remainder.prefix(max(1, limit))))
                    remainder = String(remainder.dropFirst(max(1, limit)))
                }
                if !remainder.isEmpty { chunk += (chunk.isEmpty ? "" : " ") + remainder }
            }
            if !chunk.isEmpty { chunks.append(chunk) }
        }
        return chunks
    }

    public func search(_ query: String) -> [TranscriptPassage] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return passages.indices.compactMap { index in
            let passage = passages[index]
            if !passage.ranges(of: query).isEmpty { return passage }
            // Display chunk boundaries must not hide a phrase in the transcript.
            guard index + 1 < passages.count else { return nil }
            let next = passages[index + 1]
            let joined = TranscriptPassage(id: passage.id, text: passage.text + " " + next.text,
                label: passage.label + " → " + next.label)
            let boundary = joined.text.index(joined.text.startIndex, offsetBy: passage.text.count)
            return joined.ranges(of: query).contains { $0.lowerBound < boundary && $0.upperBound > boundary } ? joined : nil
        }
    }

    /// Use the whole document when it fits. Otherwise rank excerpts locally and
    /// include neighbours; disclose partial coverage rather than silently truncate.
    public func context(for question: String, budget: Int = 30000) -> TranscriptContext {
        let costs = passages.map { $0.text.count + $0.label.count + 32 }
        if costs.reduce(0, +) <= budget { return TranscriptContext(passages: passages, totalPassages: passages.count) }
        let terms = Set(Self.words(question))
        let scores = passages.map { passage -> Int in
            let words = Set(Self.words(passage.text))
            return terms.intersection(words).count
        }
        let ranked = passages.indices.sorted { scores[$0] == scores[$1] ? $0 < $1 : scores[$0] > scores[$1] }
        var selected = Set<Int>()
        var remaining = budget
        for index in ranked {
            for candidate in [index, index - 1, index + 1] where passages.indices.contains(candidate) && !selected.contains(candidate) {
                if costs[candidate] <= remaining {
                    selected.insert(candidate); remaining -= costs[candidate]
                }
            }
        }
        return TranscriptContext(passages: selected.sorted().map { passages[$0] }, totalPassages: passages.count)
    }

    public func citedPassages(in answer: String, allowed: [TranscriptPassage]) -> [TranscriptPassage] {
        let expression = try! NSRegularExpression(pattern: "\\[T([0-9]+)\\]")
        let text = answer as NSString
        let ids = Set(expression.matches(in: answer, range: NSRange(location: 0, length: text.length)).compactMap {
            Int(text.substring(with: $0.range(at: 1))).map { $0 - 1 }
        })
        return allowed.filter { ids.contains($0.id) }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { $0.count > 2 }.map(String.init)
    }
}
