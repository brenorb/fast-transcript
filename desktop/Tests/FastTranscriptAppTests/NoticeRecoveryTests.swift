import FastTranscriptClient
import XCTest
@testable import FastTranscriptApp

@MainActor
final class NoticeRecoveryTests: XCTestCase {
    func testWatcherFailureHasOneOwnerAndANewFailureCanAppear() {
        let workspace = Workspace()
        XCTAssertTrue(workspace.meeting.beginAutomatic(stop: {}, cancel: {}))
        workspace.automatic.onEnded?("lost watcher")
        XCTAssertNil(workspace.error)
        XCTAssertEqual(workspace.meeting.error, "lost watcher")
        workspace.meeting.error = nil
        XCTAssertNil(workspace.error)
        workspace.automatic.onEnded?("new failure")
        XCTAssertEqual(workspace.error, "new failure")
        XCTAssertNil(workspace.meeting.error)
    }

    func testRefreshRetainsConfirmedValuesAndRetryClearsDiagnostics() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appendingPathComponent("helper")
        let workspace = Workspace(installation: CLIInstallation(executable: executable))
        func responses(_ script: String) throws {
            try ("#!/bin/sh\n" + script).write(to: executable, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        }
        let success = """
        case "$1" in
          agents) echo '{"version":1,"agents":[],"default_agent":"fixture"}' ;;
          calendar) echo '{"version":1,"authorization":"full_access","name_meetings":true,"queried":true,"calendars":[],"supported":true}' ;;
          meeting) echo '{"version":1,"enabled":true}' ;;
        esac
        """
        try responses(success)
        for setting in Workspace.Setting.allCases { await workspace.refresh(setting) }
        XCTAssertTrue(workspace.refreshFailures.isEmpty)
        try responses("echo 'fixture offline' >&2\nexit 1")
        for setting in Workspace.Setting.allCases { await workspace.refresh(setting) }
        XCTAssertEqual(workspace.refreshFailures.count, 3)
        XCTAssertEqual(workspace.agents?.default_agent, "fixture")
        XCTAssertEqual(workspace.calendar?.authorization, "full_access")
        XCTAssertTrue(workspace.automaticMeetingsEnabled)
        try responses(success.replacingOccurrences(of: "fixture", with: "updated"))
        await workspace.retrySettings()
        XCTAssertTrue(workspace.refreshFailures.isEmpty)
        XCTAssertEqual(workspace.agents?.default_agent, "updated")
        XCTAssertFalse(workspace.automatic.isRunning)
    }

    func testHistoryKeepsValidRowsAndExplainsAnEmptyLookupWithDocumentOpen() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = Workspace(installation: CLIInstallation(executable: root.appendingPathComponent("unused")),
                                  controlEnvironment: ["FSCRIPT_APP_DATA_DIR": root.path])
        let valid = workspace.meetingsDirectory.appendingPathComponent("good")
        let invalid = workspace.meetingsDirectory.appendingPathComponent("bad")
        for dir in [valid, invalid] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let json = Data(#"{"started_at_unix_ms":1000,"state":"stopped"}"#.utf8)
        try json.write(to: valid.appendingPathComponent("meeting.json"))
        try Data("{".utf8).write(to: invalid.appendingPathComponent("meeting.json"))
        let partial = try SavedMeeting.scan(from: workspace.meetingsDirectory)
        XCTAssertEqual(partial.items.count, 1)
        XCTAssertEqual(partial.unreadable.count, 1)
        XCTAssertTrue(partial.unreadable[0].contains("bad/meeting.json"))
        try json.write(to: invalid.appendingPathComponent("meeting.json"))
        XCTAssertTrue(try SavedMeeting.scan(from: workspace.meetingsDirectory).unreadable.isEmpty)
        XCTAssertThrowsError(try SavedMeeting.scan(from: valid.appendingPathComponent("meeting.json")))
        workspace.transcript = "Earlier meeting"
        workspace.openLastMeeting()
        for _ in 0..<100 where workspace.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(workspace.atHome)
        XCTAssertEqual(workspace.section, .history)
        XCTAssertTrue(workspace.historyMessage?.contains("Transcribe audio") == true)
        XCTAssertEqual(workspace.transcript, "Earlier meeting")
    }
}
