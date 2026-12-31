import Foundation
import FastTranscriptClient
import XCTest
@testable import FastTranscriptApp

@MainActor
final class MeetingTitleTests: XCTestCase {
    private func wait(_ check: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !check() {
            guard ContinuousClock.now < deadline else { throw ClientError("Timed out waiting for meeting name") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    // Exercise the real CLI with a private fixture provider and synthetic text.
    func testAutomaticNamesAreOptInAndRemainWithTheRightRecording() async throws {
        guard let binary = ProcessInfo.processInfo.environment["FSCRIPT_DESKTOP_TEST_CLI"] else {
            throw XCTSkip("Run scripts/test_desktop_client.py")
        }
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: root)
        }
        var env = CLIProcess.inheritedEnvironment()
        env["FSCRIPT_AGENT_PATH"] = root.path
        env["FSCRIPT_NOTES_CONFIG_FILE"] = root.appendingPathComponent("agents.json").path
        env["FSCRIPT_APP_DATA_DIR"] = root.path
        let log = root.appendingPathComponent("runs")
        env["TITLE_RUNS"] = log.path
        let agent = root.appendingPathComponent("claude")
        let script = """
        #!/bin/sh
        cat > /dev/null
        echo called >> "$TITLE_RUNS"
        sleep 0.2
        echo 'Entrega de sexta-feira'
        """
        try script.write(to: agent, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: agent.path)
        let workspace = Workspace(installation: CLIInstallation(executable: URL(fileURLWithPath: binary)),
                                  controlEnvironment: env, defaults: defaults)
        let batchPath = try XCTUnwrap(env["FSCRIPT_DESKTOP_TEST_BATCH"])
        let batchData = try Data(contentsOf: URL(fileURLWithPath: batchPath))
        let batch = try XCTUnwrap(JSONSerialization.jsonObject(with: batchData) as? [String: Any])
        func complete(_ name: String, calendar: Bool = false, speech: String = "Olá") throws -> URL {
            let dir = workspace.meetingsDirectory.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("transcript.json")
            var manifest: [String: Any] = [
                "version": 1, "sample_rate": 16000, "channels": 1, "sample_format": "s16le",
                "started_at_unix_ms": 1000, "state": "stopped", "track_frames": [42, 42],
            ]
            if calendar { manifest["calendar_event"] = ["title": "Calendar title"] }
            var result = batch
            result["text"] = speech
            result["meeting"] = manifest
            result["segments"] = nil
            try JSONSerialization.data(withJSONObject: manifest).write(to: dir.appendingPathComponent("meeting.json"))
            try JSONSerialization.data(withJSONObject: result).write(to: file)
            XCTAssertTrue(workspace.meeting.beginAutomatic(stop: {}, cancel: {}))
            func send(_ type: String, _ data: [String: Any]) throws {
                let event: [String: Any] = ["version": 1, "sequence": 0, "type": type, "data": data]
                workspace.meeting.receiveAutomatic(try JSONDecoder().decode(MeetingEvent.self, from: JSONSerialization.data(withJSONObject: event)))
            }
            try send("started", ["directory": dir.path])
            try send("recording", [:])
            try send("completed", ["output_path": file.path, "result": result])
            workspace.meeting.finishAutomatic()
            return dir
        }
        XCTAssertEqual(workspace.titles.agent, "")
        _ = try complete("disabled")
        workspace.titles.agent = "claude"
        XCTAssertEqual(MeetingTitles(defaults: defaults).agent, "claude")
        _ = try complete("empty", speech: "")
        _ = try complete("scheduled", calendar: true)
        XCTAssertEqual(workspace.sourceTitle, "Calendar title")
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.path))
        let first = try complete("named")
        try await wait { !workspace.titles.pending.isEmpty }
        XCTAssertFalse(workspace.busy)
        _ = try complete("next", calendar: true)
        try await wait { workspace.titles.pending.isEmpty }
        XCTAssertEqual(workspace.sourceTitle, "Calendar title")
        XCTAssertEqual(MeetingTitle.read(in: first), "Entrega de sexta-feira")
        let history = try SavedMeeting.load(from: workspace.meetingsDirectory)
        XCTAssertEqual(history.filter { $0.title == "Entrega de sexta-feira" }.count, 1)
        workspace.openMeeting(first)
        try await wait { !workspace.busy }
        XCTAssertNil(workspace.error)
        XCTAssertEqual(workspace.sourceTitle, "Entrega de sexta-feira")
        XCTAssertTrue(workspace.exportName.contains("Entrega de sexta-feira"))
        XCTAssertEqual(try String(contentsOf: log), "called\n")
        await workspace.shutdown()
    }

    func testFailedTitleCanRetryAndNeverChangesNotes() async throws {
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: root)
        }
        let document = root.appendingPathComponent("transcript.json")
        try Data("{}".utf8).write(to: document)
        let titles = MeetingTitles(defaults: defaults)
        titles.agent = "fixture"
        _ = await titles.generate(document: document) { _ in throw ClientError("Sign in again") }
        XCTAssertTrue(titles.failures[document]?.contains("Sign in again") == true)
        XCTAssertNil(MeetingTitle.read(in: root))
        _ = await titles.generate(document: document) { _ in Data(#"{"notes":"Recovered title"}"#.utf8) }
        XCTAssertNil(titles.failures[document])
        XCTAssertEqual(MeetingTitle.read(in: root), "Recovered title")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("notes.md").path))
    }
}
