import AppKit
import SwiftUI
import XCTest
@testable import FastTranscriptApp

@MainActor
final class WorkspaceLayoutTests: XCTestCase {
    func testDictationHintUsesRegisteredShortcutOrFileMenu() {
        XCTAssertEqual(DictationControls.hint("Control-Shift-D"), "Hold Control-Shift-D to dictate anywhere")
        XCTAssertTrue(DictationControls.hint(nil).contains("File → Start dictation"))
    }

    func testExpandedIntervalFitsBesideSidebar() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        XCTAssertNil(workspace.rangeSummary)
        workspace.rangeMode = .last
        XCTAssertEqual(workspace.rangeSummary, "Last 5:00")
        workspace.rangeMode = .interval
        workspace.rangeStart = "2:00"
        XCTAssertEqual(workspace.rangeSummary, "2:00 to end")
        workspace.models = ModelCatalog(version: 1, saved_default: nil, environment_override: nil,
                                        effective_model: "parakeet-ultra", models: [])
        workspace.agents = AgentCatalog(version: 1, default_agent: "codex", agents: [])
        let options = NSHostingView(rootView: TranscriptionOptions(workspace: workspace, expanded: .constant(true)).fixedSize())
        XCTAssertLessThanOrEqual(options.fittingSize.width, 720 - 185 - 56)
    }

    func testEmptySpeechDoesNotLaunchNotesAgent() async {
        let workspace = Workspace(installation: CLIInstallation(executable: URL(fileURLWithPath: "/unused")))
        workspace.completedURL = URL(fileURLWithPath: "/fixture/transcript.json")
        for text in ["", "  \n"] {
            workspace.transcript = text
            XCTAssertFalse(workspace.canGenerateNotes)
            workspace.generateNotes()
            XCTAssertNil(workspace.operation)
        }
        workspace.transcript = "Spoken text"
        XCTAssertTrue(workspace.canGenerateNotes)
    }

    func testHomePreservesTranscriptAndYieldsToActiveJobs() {
        let workspace = Workspace()
        XCTAssertTrue(workspace.atHome)
        workspace.transcript = "Saved"
        XCTAssertFalse(workspace.atHome)
        workspace.showingHome = true
        workspace.section = .transcribe
        XCTAssertTrue(workspace.atHome)
        workspace.operation = "Transcribing"
        XCTAssertFalse(workspace.atHome)
        XCTAssertEqual(workspace.transcript, "Saved")
    }

    func testSavedMeetingLeavesRoomForReadingAtMinimumWidth() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        workspace.meeting.directory = URL(fileURLWithPath: "/fixture")
        workspace.completedURL = workspace.meeting.directory?.appendingPathComponent("transcript.json")
        workspace.sourceTitle = String(repeating: "Meeting title ", count: 20)
        workspace.transcript = String(repeating: "A long transcript. ", count: 300)
        workspace.notes = "Summary"
        let host = NSHostingView(rootView: ContentView(workspace: workspace).frame(width: 720, height: 500))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func scroll(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(scroll).first
        }
        host.layoutSubtreeIfNeeded()
        let reader = try XCTUnwrap(scroll(host))
        XCTAssertGreaterThan(reader.bounds.height, 350)
        reader.contentView.scroll(to: NSPoint(x: 0, y: 100))
        let offset = reader.contentView.bounds.minY
        XCTAssertGreaterThan(offset, 0)
        workspace.showingHome = true
        try await Task.sleep(for: .milliseconds(80))
        workspace.showingHome = false
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(scroll(host) === reader)
        XCTAssertEqual(reader.contentView.bounds.minY, offset, accuracy: 1)
        XCTAssertFalse(workspace.hasCancellableJob)
        for state in [DictationController.State.preparing, .starting] {
            workspace.dictation.state = state
            XCTAssertTrue(workspace.hasCancellableJob)
        }
        workspace.dictation.state = .off
        workspace.operation = "Creating notes"
        XCTAssertTrue(workspace.hasCancellableJob)
    }
}
