import XCTest
@testable import FastTranscriptIntelligence

final class TranscriptDocumentTests: XCTestCase {
    func testSearchIsLiteralCaseAndAccentInsensitiveAndPreservesUnicodeRanges() {
        let document = TranscriptDocument(text: "AÇÃO com café ☕. Acao novamente.\nA different passage.")
        XCTAssertEqual(document.search(" ação ").map(\.id), [0])
        let passage = document.passages[0]
        XCTAssertEqual(passage.ranges(of: "acao").map { String(passage.text[$0]) }, ["AÇÃO", "Acao"])
        XCTAssertEqual(document.search("☕").count, 1)
        XCTAssertTrue(document.search(".*").isEmpty)
        XCTAssertTrue(document.search(" \n").isEmpty)
        XCTAssertTrue(document.search("absent").isEmpty)
    }

    func testChunksDoNotLoseWordsOrExceedBudgetEvenForUnbrokenTokens() {
        let text = (0..<1500).map { "word\($0)" }.joined(separator: " ")
        let chunks = TranscriptDocument.chunks(text)
        XCTAssertEqual(chunks.joined(separator: " "), text)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 1200 })
        let unbroken = String(repeating: "界", count: 2501)
        XCTAssertEqual(TranscriptDocument.chunks(unbroken).joined(), unbroken)
        XCTAssertTrue(TranscriptDocument.chunks(unbroken).allSatisfy { $0.count <= 1200 })
        XCTAssertTrue(TranscriptDocument(text: " \n\n ").passages.isEmpty)
    }

    func testSearchFindsPhrasesAcrossDisplayChunkBoundaries() {
        let document = TranscriptDocument(passages: [
            TranscriptPassage(id: 0, text: "We agreed on", label: "00:00"),
            TranscriptPassage(id: 1, text: "Friday delivery.", label: "00:10"),
        ])
        let matches = document.search("on Friday")
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.text, "We agreed on Friday delivery.")
        XCTAssertEqual(document.search("Friday").map(\.id), [1])
    }

    func testShortContextUsesEveryPassageAndCitationsAreRestrictedToSentSources() {
        let document = TranscriptDocument(text: "First decision.\nSecond decision.")
        let context = document.context(for: "decisions")
        XCTAssertFalse(context.isPartial)
        XCTAssertEqual(context.passages, document.passages)
        XCTAssertTrue(context.text.contains("[T2] Passage 2"))
        XCTAssertEqual(document.citedPassages(in: "[T2] and [T999] and [T2] [T0]", allowed: context.passages).map(\.id), [1])
        XCTAssertTrue(document.citedPassages(in: "[T1]", allowed: [document.passages[1]]).isEmpty)
    }

    func testLongContextFindsRelevantLatePassagesAndDisclosesCoverage() {
        let passages = (0..<100).map { TranscriptPassage(id: $0,
            text: $0 == 90 ? "Orçamento: decisão aprovada." : String(repeating: "other words ", count: 20), label: "00:00") }
        let document = TranscriptDocument(passages: passages)
        let context = document.context(for: "ORCAMENTO", budget: 1000)
        XCTAssertTrue(context.isPartial)
        XCTAssertEqual(context.totalPassages, 100)
        XCTAssertTrue(context.passages.contains { $0.id == 90 })
        XCTAssertTrue(context.passages.contains { $0.id == 89 })
        XCTAssertEqual(context.passages.map(\.id), context.passages.map(\.id).sorted())
        XCTAssertLessThanOrEqual(context.passages.reduce(0) { $0 + $1.text.count + $1.label.count + 32 }, 1000)
        XCTAssertTrue(document.context(for: "test", budget: 0).passages.isEmpty)
    }
}
