import FastTranscriptClient
import XCTest
@testable import FastTranscriptApp

@MainActor
final class MeetingExportTests: XCTestCase {
    func testMeetingNamesSeparateSessionsAndNotes() async throws {
        let workspace = Workspace()
        XCTAssertEqual(workspace.exportName, "Transcript")
        workspace.meeting.directory = URL(fileURLWithPath: "/meetings/first")
        let manifest = #"{"state":"stopped","track_frames":[1,1],"started_at_unix_ms":1797359652956,"calendar_event":{"title":"Design / Review: São Paulo"}}"#
        workspace.meeting.manifest = try JSONDecoder().decode(MeetingManifest.self, from: Data(manifest.utf8))
        let name = workspace.exportName
        XCTAssertTrue(name.hasPrefix("2026-12-"))
        XCTAssertTrue(name.contains(" - Design Review São Paulo - Transcript - "))
        workspace.meeting.directory = URL(fileURLWithPath: "/meetings/second")
        XCTAssertNotEqual(name, workspace.exportName)
        workspace.meeting.directory = URL(fileURLWithPath: "/other/first")
        XCTAssertEqual(name, workspace.exportName)
        workspace.pane = .notes
        XCTAssertEqual(workspace.exportName, name.replacingOccurrences(of: "Transcript", with: "Notes"))
        workspace.meeting.manifest = nil
        XCTAssertTrue(workspace.exportName.hasPrefix("Meeting - Notes - "))
        workspace.meeting.clearPresentation()
        XCTAssertEqual(workspace.exportName, "Notes")
    }

    func testLongCalendarTitleLeavesRoomForExtension() async throws {
        let workspace = Workspace()
        workspace.meeting.directory = URL(fileURLWithPath: "/meetings/first")
        let title = String(repeating: "🎙️", count: 200)
        let data = try JSONSerialization.data(withJSONObject: ["state": "stopped", "track_frames": [1, 1],
            "calendar_event": ["title": title], "started_at_unix_ms": 1797359652956])
        workspace.meeting.manifest = try JSONDecoder().decode(MeetingManifest.self, from: data)
        XCTAssertLessThan((workspace.exportName + ".json").utf8.count, 255)
        XCTAssertTrue(workspace.exportName.contains(" - Transcript - "))
    }
}
