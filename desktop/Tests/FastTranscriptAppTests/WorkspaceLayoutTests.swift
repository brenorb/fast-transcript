import AppKit
import SwiftUI
import XCTest
@testable import FastTranscriptApp

@MainActor
final class WorkspaceLayoutTests: XCTestCase {
    func testSourceActionsAndExpandedIntervalFitSmallWindow() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        workspace.lastMeetingDirectory = URL(fileURLWithPath: "/fixture")
        workspace.rangeMode = .interval
        workspace.models = ModelCatalog(version: 1, saved_default: nil, environment_override: nil,
                                        effective_model: "parakeet-ultra", models: [])
        workspace.agents = AgentCatalog(version: 1, default_agent: "codex", agents: [])
        let actions = NSHostingView(rootView: SourceActions(workspace: workspace))
        let options = NSHostingView(rootView: TranscriptionOptions(workspace: workspace, expanded: .constant(true)).fixedSize())
        // At 720 pt, the window has 20 pt margins and settings needs 60 pt.
        XCTAssertGreaterThan(actions.fittingSize.width, 0)
        XCTAssertLessThanOrEqual(actions.fittingSize.width, 620)
        XCTAssertLessThanOrEqual(options.fittingSize.width, 680)
    }
}
