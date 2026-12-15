import XCTest
@testable import FastTranscriptApp

final class MeetingHistoryTests: XCTestCase {
    @MainActor
    func testOpenLastMeetingOffersTranscriptionWithoutRunningTheCLI() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = Workspace(installation: CLIInstallation(executable: root.appendingPathComponent("unused")))
        workspace.lastMeetingDirectory = root
        workspace.transcript = "Previous document"
        workspace.showingHome = true
        workspace.openLastMeeting()
        XCTAssertNotNil(workspace.error)
        XCTAssertEqual(workspace.transcript, "Previous document")
        try Data("{}".utf8).write(to: root.appendingPathComponent("meeting.json"))
        try Data([1, 2]).write(to: root.appendingPathComponent("microphone.pcm"))
        workspace.openLastMeeting()
        XCTAssertNil(workspace.error)
        XCTAssertFalse(workspace.atHome)
        XCTAssertTrue(workspace.awaitingSavedTranscription)
        XCTAssertEqual(workspace.meeting.directory, root)
        XCTAssertFalse(workspace.busy)
        XCTAssertNil(workspace.completedURL)
    }

    func testLocalHistoryUsesRecordingDatesAndDistinguishesSavedAudio() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertTrue(try SavedMeeting.load(from: root).isEmpty)
        func add(_ name: String, _ json: String) throws -> URL {
            let directory = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(json.utf8).write(to: directory.appendingPathComponent("meeting.json"))
            return directory
        }
        let old = try add("older", #"{"started_at_unix_ms":1000}"#)
        let new = try add("newer", #"{"started_at_unix_ms":2000,"calendar_event":{"title":"Review"}}"#)
        try Data().write(to: new.appendingPathComponent("transcript.json"))
        _ = try add("broken", "{")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: old)
        let items = try SavedMeeting.load(from: root)
        XCTAssertEqual(items.map(\.title), ["Review", "Meeting"])
        XCTAssertEqual(items.map(\.hasTranscript), [true, false])
        let pending = try XCTUnwrap(items.last)
        XCTAssertFalse(pending.shouldOpen)
        try Data().write(to: old.appendingPathComponent("transcript.json"))
        XCTAssertTrue(pending.shouldOpen)
        XCTAssertEqual(items.first?.date, Date(timeIntervalSince1970: 2))
    }
}
