import AppKit
import Foundation
import FastTranscriptClient
import XCTest
@testable import FastTranscriptApp

@MainActor
final class DictationSessionTests: XCTestCase {
    private func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(60)
        while !condition() {
            guard ContinuousClock.now < deadline else { throw ClientError("Dictation timed out") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func testLateAuthorizationCannotResetReplacementSession() async throws {
        var prompts: [CheckedContinuation<Bool, Never>] = []
        let controller = DictationController {
            await withCheckedContinuation { prompts.append($0) }
        }
        controller.configure(executable: URL(fileURLWithPath: "/missing/fscript"),
                             directory: FileManager.default.temporaryDirectory, environment: [:])
        controller.holdShortcut(true)
        try await wait { prompts.count == 1 }
        let cancelled = try XCTUnwrap(controller.cancel())
        XCTAssertFalse(controller.isRunning)
        controller.holdShortcut(true)
        try await wait { prompts.count == 2 }
        prompts[0].resume(returning: false)
        await cancelled.value
        XCTAssertTrue(controller.isRunning)
        XCTAssertEqual(controller.state, .preparing)
        prompts[1].resume(returning: false)
        try await wait { !controller.isRunning }
        XCTAssertEqual(controller.state, .failed)
        XCTAssertNotNil(controller.error)
    }

    func testLiveColdAndWarmDictation() async throws {
        var environment = CLIProcess.inheritedEnvironment()
        guard let binary = environment["FSCRIPT_LIVE_DICTATION_CLI"] else {
            throw XCTSkip("Opt in with FSCRIPT_LIVE_DICTATION_CLI and a locally installed model")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../tests/fixtures/jfk.wav").standardizedFileURL
        environment["FSCRIPT_CAPTURE_TEST_WAV"] = source.path
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let paste = DictationPaste(defaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)),
                                   board: board, captureTarget: { nil })
        _ = NSApplication.shared
        let workspace = Workspace(paste: paste)
        let controller = workspace.dictation
        controller.configure(executable: URL(fileURLWithPath: binary), directory: root, environment: environment)
        workspace.registerDictationShortcut()
        XCTAssertNotNil(workspace.shortcutLabel)
        defer { workspace.prepareToQuit(); controller.cancel() }
        var clips: [RecordingEvent] = []
        let present = try XCTUnwrap(controller.onCompleted)
        controller.onCompleted = { present($0); clips.append($0) }
        for index in 0..<2 {
            try sendShortcutEdge(pressed: true)
            try await wait { controller.state == .recording || controller.error != nil }
            if let error = controller.error { return XCTFail(error) }
            try await Task.sleep(for: .milliseconds(11250))
            try sendShortcutEdge(pressed: false)
            try await wait { clips.count > index || controller.error != nil }
            if let error = controller.error { return XCTFail(error) }
            let text = try XCTUnwrap(clips[index].data.result?.text)
            XCTAssertEqual(workspace.transcript, text)
            XCTAssertEqual(board.string(forType: .string), text.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " "))
            XCTAssertTrue(text.localizedCaseInsensitiveContains("country"), text)
            XCTAssertEqual(clips[index].data.model_reused, index > 0)
            XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(clips[index].data.output_path)))
        }
        await controller.shutdown()
        XCTAssertFalse(controller.isRunning)
    }
}
