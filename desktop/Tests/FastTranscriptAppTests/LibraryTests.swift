import XCTest
@testable import FastTranscriptApp

final class LibraryTests: XCTestCase {
    func testLongPassageTimes() {
        XCTAssertEqual(timeLabel(7383.6), "02:03:03")
    }

    @MainActor
    func testLibraryOpensImportsAndNotesWithTheRealCLI() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let binary = env["FSCRIPT_DESKTOP_TEST_CLI"], let fixture = env["FSCRIPT_DESKTOP_TEST_BATCH"] else {
            throw XCTSkip("Run scripts/test_desktop_client.py with fixture documents")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("import")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = folder.appendingPathComponent("transcript.json")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: fixture), to: original)
        try Data("release-notes".utf8).write(to: folder.appendingPathComponent("notes.md"))
        let workspace = Workspace(installation: CLIInstallation(executable: URL(fileURLWithPath: binary)))
        for query in ["", "release-notes", "--help"] {
            let data = try await workspace.libraryOutput(["library", "--root", root.path, "--", query])
            let report = try JSONDecoder().decode(LibraryReport.self, from: data)
            XCTAssertEqual(report.items.count, query == "--help" ? 0 : 1)
            guard query == "release-notes" else { continue }
            let entry = try XCTUnwrap(report.items.first)
            XCTAssertTrue(entry.notes)
            workspace.openDocument(entry.url, title: entry.title, isMeeting: false, showNotes: true)
            for _ in 0..<300 where workspace.busy { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertNil(workspace.error)
            XCTAssertEqual(workspace.displayedText, "release-notes")
            XCTAssertFalse(workspace.transcript.isEmpty)
            XCTAssertNil(workspace.meeting.directory)
        }
    }
}
