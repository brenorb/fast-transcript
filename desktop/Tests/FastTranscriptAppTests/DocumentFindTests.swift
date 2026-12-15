import AppKit
import FastTranscriptClient
import SwiftUI
import XCTest
@testable import FastTranscriptApp

@MainActor
final class DocumentFindTests: XCTestCase {
    func testReaderSelectionAndRegeneratedNotes() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        workspace.completedURL = URL(fileURLWithPath: "/tmp/meeting/transcript.json")
        workspace.transcript = "First second"
        let data = #"[{"start_s":0,"end_s":1,"speaker":"A","text":"First"},{"start_s":1,"end_s":2,"speaker":"B","text":"second"}]"#
        workspace.meetingParagraphs = try JSONDecoder().decode([TranscriptSegment].self, from: Data(data.utf8))
        let host = NSHostingView(rootView: ContentView(workspace: workspace).frame(width: 720, height: 500))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let reader = try XCTUnwrap(workspace.find.reader)
        XCTAssertFalse(reader.isEditable)
        XCTAssertTrue(reader.isSelectable && reader.usesFindBar && reader.isIncrementalSearchingEnabled)
        XCTAssertEqual(reader.string, "A\nFirst\nB\nsecond")
        reader.selectAll(nil)
        XCTAssertEqual(reader.selectedRange().length, reader.string.utf16.count)
        workspace.notes = "Original"
        workspace.pane = .notes
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(workspace.find.reader?.string, "Original")
        workspace.notes = "Revised"
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(workspace.find.reader?.string, "Revised")
        XCTAssertTrue(workspace.find.available)
        workspace.showingHome = true
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(workspace.find.available)
    }
}
