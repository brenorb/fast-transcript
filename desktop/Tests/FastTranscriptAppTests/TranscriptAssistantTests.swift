import AppKit
import SwiftUI
import XCTest
import FastTranscriptIntelligence
import FastTranscriptClient
@testable import FastTranscriptApp

private actor DeferredModel: TranscriptModelServing {
    private var continuation: CheckedContinuation<String, Error>?
    private(set) var requests = 0
    func answer(configuration: ModelConfiguration, key: String, question: String, context: TranscriptContext, history: [ModelMessage]) async throws -> String {
        requests += 1
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }
    func test(configuration: ModelConfiguration, key: String) async throws {}
    func finish(_ text: String) { continuation?.resume(returning: text); continuation = nil }
    func fail() { continuation?.resume(throwing: TranscriptModelError("Fixture failed")); continuation = nil }
}

@MainActor
final class TranscriptAssistantTests: XCTestCase {
    private func preferences() -> UserDefaults {
        let name = "com.brenorb.FastTranscript.AssistantTests.\(UUID().uuidString)"
        let preferences = UserDefaults(suiteName: name)!
        addTeardownBlock { preferences.removePersistentDomain(forName: name) }
        return preferences
    }
    private func wait(_ condition: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !(await condition()) {
            guard Date() < deadline else { throw TranscriptModelError("Timed out waiting for assistant state") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func testSettingsPersistWithoutSecretsAndKeychainFailurePreservesSavedSettings() throws {
        let preferences = preferences()
        var secrets: [String: String] = [:]
        let assistant = TranscriptAssistant(preferences: preferences, readKey: { secrets[$0] ?? "" }, saveKey: { secrets[$1] = $0 })
        let configuration = ModelConfiguration()
        try assistant.save(configuration, key: "PRIVATE_TEST_KEY")
        XCTAssertEqual(try assistant.key(for: configuration), "PRIVATE_TEST_KEY")
        let saved = try XCTUnwrap(preferences.data(forKey: "transcriptModelConfiguration"))
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("PRIVATE_TEST_KEY"))
        let restored = TranscriptAssistant(preferences: preferences, readKey: { secrets[$0] ?? "" }, saveKey: { _, _ in throw TranscriptModelError("Keychain locked") })
        XCTAssertTrue(restored.configured)
        XCTAssertEqual(restored.configuration, configuration)
        XCTAssertThrowsError(try restored.save(ModelConfiguration(model: "another-model"), key: "new-key"))
        XCTAssertEqual(restored.configuration, configuration)
        XCTAssertEqual(preferences.data(forKey: "transcriptModelConfiguration"), saved)
        XCTAssertThrowsError(try assistant.save(configuration, key: ""))
    }

    func testAnswerReferencesAndFailurePreserveTheQuestionForRetry() async throws {
        let model = DeferredModel()
        let assistant = TranscriptAssistant(preferences: preferences(), client: model, readKey: { _ in "test" }, saveKey: { _, _ in })
        try assistant.save(ModelConfiguration(), key: "test")
        let document = TranscriptDocument(text: "Friday delivery.")
        assistant.question = "When is delivery?"
        assistant.ask(document: document)
        try await wait { await model.requests == 1 }
        await model.fail()
        try await wait { !assistant.asking }
        XCTAssertEqual(assistant.question, "When is delivery?")
        XCTAssertEqual(assistant.error, "Fixture failed")
        assistant.ask(document: document)
        try await wait { await model.requests == 2 }
        await model.finish("Friday [T1], invented [T999].")
        try await wait { !assistant.asking }
        XCTAssertEqual(assistant.answers.count, 1)
        XCTAssertEqual(assistant.answers.first?.sources.map(\.id), [0])
        XCTAssertEqual(assistant.question, "")
        XCTAssertNil(assistant.error)
    }

    func testResetDropsLateAnswersEvenWhenProviderIgnoresCancellation() async throws {
        let model = DeferredModel()
        let assistant = TranscriptAssistant(preferences: preferences(), client: model, readKey: { _ in "test" }, saveKey: { _, _ in })
        try assistant.save(ModelConfiguration(), key: "test")
        assistant.question = "Old question"
        assistant.ask(document: TranscriptDocument(text: "Old transcript."))
        try await wait { await model.requests == 1 }
        assistant.reset()
        await model.finish("Old answer [T1]")
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertFalse(assistant.asking)
        XCTAssertTrue(assistant.answers.isEmpty)
        XCTAssertNil(assistant.error)
        XCTAssertEqual(assistant.question, "")
    }

    func testWorkspaceUsesCanonicalReadingParagraphsForQuestionSources() throws {
        let workspace = Workspace()
        workspace.transcript = "Fallback must not replace the canonical reading."
        workspace.meetingParagraphs = try JSONDecoder().decode([FastTranscriptClient.TranscriptSegment].self,
            from: Data(#"[{"start_s":75,"end_s":90,"text":"Canonical decision.","speaker":"Alex"}]"#.utf8))
        XCTAssertEqual(workspace.transcriptDocument.passages.first?.text, "Canonical decision.")
        XCTAssertEqual(workspace.transcriptDocument.passages.first?.label, "01:15 · Alex")
    }

    func testNativeLayoutsAndCaptureReviewImagesWhenRequested() async throws {
        _ = NSApplication.shared
        let model = DeferredModel()
        let assistant = TranscriptAssistant(preferences: preferences(), client: model, readKey: { _ in "" }, saveKey: { _, _ in })
        try assistant.save(ModelConfiguration(provider: .ollama, baseURL: ModelProvider.ollama.baseURL, model: "qwen3:8b"), key: "")
        let workspace = Workspace(assistant: assistant)
        workspace.status = "Complete · saved locally"
        workspace.sourceTitle = "Product planning · December 6"
        workspace.transcript = "Alex: Let's deliver the first version on Friday. The focus is transcript search and questions.\nSam: I'll prepare the draft and review the open questions with the team.\nAlex: Keep the setup simple. We need a local model option and a clear way to test the connection."
        workspace.completedURL = URL(fileURLWithPath: "/fixture/transcript.json")
        assistant.question = "What are the next steps?"
        assistant.ask(document: workspace.transcriptDocument)
        try await wait { await model.requests == 1 }
        await model.finish("Deliver the first version on Friday, focusing on transcript search and questions. [T1]\nSam will prepare the draft and review open questions with the team. [T2]")
        try await wait { !assistant.asking }
        try await capture(ContentView(workspace: workspace), name: "transcript", width: 1120, height: 760)
        workspace.settingsSection = .ai
        try await capture(AppSettingsView(workspace: workspace), name: "settings-ai", width: 900, height: 780)
        workspace.settingsSection = .transcription
        try await capture(AppSettingsView(workspace: workspace), name: "settings-transcription", width: 900, height: 780)
    }

    private func capture<V: View>(_ view: V, name: String, width: CGFloat, height: CGFloat) async throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()
        // Hosted runners may constrain native windows to a 1024px display.
        XCTAssertGreaterThanOrEqual(host.frame.width, min(width, 720))
        guard let output = ProcessInfo.processInfo.environment["FSCRIPT_DESKTOP_SCREENSHOTS"] else { return }
        let directory = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
