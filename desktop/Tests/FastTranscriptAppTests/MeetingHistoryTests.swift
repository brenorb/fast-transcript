import XCTest
@testable import FastTranscriptApp

final class MeetingHistoryTests: XCTestCase {
    @MainActor
    func testOpenSpecificMeetingOffersTranscriptionWithoutRunningTheCLI() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = Workspace(installation: CLIInstallation(executable: root.appendingPathComponent("unused")))
        workspace.transcript = "Previous document"
        workspace.showingHome = true
        workspace.openMeeting(root)
        XCTAssertNotNil(workspace.error)
        XCTAssertEqual(workspace.transcript, "Previous document")
        try Data("{}".utf8).write(to: root.appendingPathComponent("meeting.json"))
        try Data([1, 2]).write(to: root.appendingPathComponent("microphone.pcm"))
        workspace.openMeeting(root)
        XCTAssertNil(workspace.error)
        XCTAssertFalse(workspace.atHome)
        XCTAssertTrue(workspace.awaitingSavedTranscription)
        XCTAssertEqual(workspace.meeting.directory, root)
        XCTAssertFalse(workspace.busy)
        XCTAssertNil(workspace.completedURL)
    }

    func testHistoryMarksOnlyMeetingsWithRecordedIssues() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for (index, json) in [
            #"{"started_at_unix_ms":1,"state":"interrupted"}"#,
            #"{"started_at_unix_ms":2,"state":"stopped","route_interruptions":[{"track":"system","reason":"changed"}]}"#,
            #"{"started_at_unix_ms":3,"state":"stopped"}"#,
        ].enumerated() {
            let directory = root.appendingPathComponent(String(index))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(json.utf8).write(to: directory.appendingPathComponent("meeting.json"))
        }
        XCTAssertEqual(try SavedMeeting.load(from: root).map(\.audioNotice),
                       [nil, "1 audio interruption", "Recording interrupted"])
    }

    func testLastMeetingUsesRecordingDateAndOnlyCompletedSpeech() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func add(_ time: Int, _ state: String, _ transcript: String?) throws {
            let directory = root.appendingPathComponent(String(time))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let manifest = #"{"started_at_unix_ms":\#(time),"state":"\#(state)"}"#
            try Data(manifest.utf8).write(to: directory.appendingPathComponent("meeting.json"))
            try transcript.map { try Data($0.utf8).write(to: directory.appendingPathComponent("transcript.json")) }
        }
        try add(900, "stopped", #"{"text":" \n "}"#)
        try add(800, "interrupted", #"{"text":"Partial"}"#)
        try add(700, "recording", #"{"text":"Live"}"#)
        try add(600, "stopped", nil)
        try add(500, "stopped", "{")
        XCTAssertNil(try SavedMeeting.latestWithSpeech(in: root))
        try add(400, "stopped", #"{"text":"Hello"}"#)
        try add(300, "stopped", #"{"text":"Older meeting"}"#)
        XCTAssertEqual(try SavedMeeting.latestWithSpeech(in: root)?.lastPathComponent, "400")
        XCTAssertEqual(try SavedMeeting.load(from: root).count, 7)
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
