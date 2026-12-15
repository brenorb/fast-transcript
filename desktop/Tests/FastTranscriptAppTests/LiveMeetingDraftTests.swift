import FastTranscriptClient
import SwiftUI
import XCTest
@testable import FastTranscriptApp

final class LiveMeetingDraftTests: XCTestCase {
    private func segment(_ text: String, _ start: Double, _ end: Double) throws -> TranscriptSegment {
        let data = try JSONSerialization.data(withJSONObject: ["text": text, "start_s": start, "end_s": end])
        return try JSONDecoder().decode(TranscriptSegment.self, from: data)
    }

    func testProgressiveAgreementSurvivesReflowAndAcceptsCorrections() throws {
        var draft = LiveMeetingDraft()
        let first = try segment("Olá, vamos testar", 0, 2)
        draft.update(segments: [first], paragraphs: [first], through: 0)
        XCTAssertEqual(draft.grayByParagraph, [0: [true, true, true]])
        let next = try segment("Olá, vamos tentar agora", 0, 4)
        draft.update(segments: [next], paragraphs: [next], through: 0)
        XCTAssertEqual(draft.grayByParagraph, [0: [true, true]])
        let display = draft.styled(next.text, at: 0)
        XCTAssertEqual(String(display.characters), next.text)
        XCTAssertNil(display.runs.first?.foregroundColor)
        XCTAssertEqual(display.runs.last?.foregroundColor, Color(nsColor: .secondaryLabelColor))
        let split = try [segment("Olá, vamos tentar", 0, 3), segment("agora", 3, 4)]
        draft.update(segments: split, paragraphs: split, through: 0)
        XCTAssertEqual(draft.grayByParagraph, [0: [true], 1: [true]])
        draft.update(segments: split, paragraphs: [next], through: 3)
        XCTAssertEqual(draft.grayByParagraph, [0: [true]])
        draft.update(segments: split, paragraphs: [next], through: 4)
        XCTAssertTrue(draft.grayByParagraph.isEmpty)
        XCTAssertEqual(draft.styled(next.text, at: 0), AttributedString(next.text))
    }

    func testAnOverlappingShortReplyCannotHideAnUnsettledLongTurn() throws {
        let turns = try [segment("Long turn", 0, 6), segment("Yes", 2, 3)]
        var draft = LiveMeetingDraft()
        draft.update(segments: turns, paragraphs: turns, through: 4)
        XCTAssertEqual(draft.grayByParagraph, [0: [true, true]])
        draft.update(segments: turns, paragraphs: turns, through: 6)
        XCTAssertTrue(draft.grayByParagraph.isEmpty)
    }

    @MainActor
    func testMeetingUpdatesPreserveCopyTextAndReleaseGrayOnCompletion() async throws {
        let workspace = Workspace()
        let s = #"{"text":"Ação 🐝","start_s":0,"end_s":2}"#
        func send(_ type: String, _ payload: String) throws {
            let json = #"{"version":1,"sequence":1,"type":"\#(type)","data":\#(payload)}"#
            workspace.meeting.onEvent?(try JSONDecoder().decode(MeetingEvent.self, from: Data(json.utf8)))
        }
        try send("update", #"{"text":"Ação 🐝","segments":[\#(s)],"committed_through_s":0}"#)
        XCTAssertEqual(workspace.meetingDraft.grayByParagraph, [0: [true, true]])
        XCTAssertEqual(workspace.transcript, "Ação 🐝")
        try send("completed", #"{"result":{"text":"Ação 🐝","segments":[\#(s)]}}"#)
        XCTAssertTrue(workspace.meetingDraft.grayByParagraph.isEmpty)
        XCTAssertEqual(workspace.transcript, "Ação 🐝")
    }
    @MainActor
    func testTransientBreakNeverReachesReaderAndFinalWins() async throws {
        let workspace = Workspace()
        let meeting = workspace.meeting
        XCTAssertTrue(meeting.beginAutomatic(stop: {}, cancel: {}))
        func send(_ type: String, _ payload: String) throws {
            let json = #"{"version":1,"sequence":1,"type":"\#(type)","data":\#(payload)}"#
            meeting.receiveAutomatic(try JSONDecoder().decode(MeetingEvent.self, from: Data(json.utf8)))
        }
        XCTAssertNil(meeting.recordingStartedAt)
        try send("recording", "{}")
        let start = try XCTUnwrap(meeting.recordingStartedAt)
        let one = #"{"text":"One","start_s":0,"end_s":2}"#
        let two = #"{"text":"two","start_s":2,"end_s":4}"#
        let split = #"{"committed_through_s":0,"text":"One two","segments":[\#(one),\#(two)]}"#
        try send("update", #"{"text":"One","segments":[\#(one)]}"#)
        XCTAssertEqual(workspace.transcript, "One")
        try send("update", split)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(workspace.meetingParagraphs.count, 1)
        try send("update", #"{"committed_through_s":0,"text":"One two three","segments":[{"text":"One two three","start_s":0,"end_s":6}]}"#)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(workspace.meetingParagraphs.map(\.text), ["One two three"])
        XCTAssertEqual(workspace.meetingDraft.grayByParagraph, [0: [true]])
        try send("update", split)
        XCTAssertEqual(meeting.recordingStartedAt, start)
        try send("completed", #"{"result":{"text":"Final","segments":[]}}"#)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(workspace.transcript, "Final")
        XCTAssertTrue(workspace.meetingParagraphs.isEmpty)
        meeting.finishAutomatic()
        XCTAssertTrue(meeting.beginAutomatic(stop: {}, cancel: {}))
        XCTAssertNil(meeting.recordingStartedAt)
    }
}
