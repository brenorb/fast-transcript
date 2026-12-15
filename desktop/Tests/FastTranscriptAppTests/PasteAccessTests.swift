import AppKit
import Foundation
import XCTest
@testable import FastTranscriptApp

@MainActor
final class PasteAccessTests: XCTestCase {
    private func fixture() throws -> (Workspace, URL) {
        guard ProcessInfo.processInfo.environment["FSCRIPT_APP_PREFERENCES_SUITE"] != nil else {
            throw XCTSkip("Run scripts/test_desktop_client.py with isolated defaults")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("fscript")
        let script = #"""
        #!/bin/sh
        cd "$(dirname "$0")" || exit 1
        echo "$*" >> calls
        cat response
        """#
        try script.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        return (Workspace(installation: CLIInstallation(executable: helper)), root)
    }

    private func respond(_ root: URL, supported: Bool = true, granted: Bool) throws {
        let json = #"{"version":1,"paste":{"supported":\#(supported),"granted":\#(granted)}}"#
        try json.write(to: root.appendingPathComponent("response"), atomically: true, encoding: .utf8)
    }

    func testOnlyDeniedExplicitRequestOpensAccessibility() async throws {
        let (workspace, root) = try fixture()
        defer { workspace.setAutomaticPaste(false) }
        var opened: [URL] = []
        workspace.openSettings = { opened.append($0); return false }
        for (supported, granted) in [(true, true), (false, false), (true, false)] {
            try respond(root, supported: supported, granted: granted)
            workspace.setAutomaticPaste(true)
            await workspace.permissionTask?.value
            XCTAssertEqual(opened.count, supported && !granted ? 1 : 0)
            workspace.setAutomaticPaste(false)
        }
        XCTAssertEqual(opened.first?.absoluteString, "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        let calls = try String(contentsOf: root.appendingPathComponent("calls"), encoding: .utf8)
        XCTAssertEqual(calls, String(repeating: "permissions --json --quiet --request paste\n", count: 3))
    }

    func testReturnFromSettingsRechecksWithoutPromptOrClearingOtherErrors() async throws {
        let (workspace, root) = try fixture()
        defer { workspace.setAutomaticPaste(false) }
        var opens = 0
        workspace.openSettings = { _ in opens += 1; return true }
        try respond(root, granted: false)
        workspace.error = "Unrelated error"
        workspace.setAutomaticPaste(true)
        workspace.refreshPasteAccess() // Activation during the request must not replace it.
        await workspace.permissionTask?.value
        XCTAssertNotNil(workspace.pasteAccessWarning)
        let delegate = ApplicationDelegate()
        delegate.attach(workspace)
        let activation = Notification(name: NSApplication.didBecomeActiveNotification)
        delegate.applicationDidBecomeActive(activation)
        await workspace.permissionTask?.value
        XCTAssertNotNil(workspace.pasteAccessWarning)
        try respond(root, granted: true)
        delegate.applicationDidBecomeActive(activation)
        await workspace.permissionTask?.value
        XCTAssertNil(workspace.pasteAccessWarning)
        XCTAssertEqual(workspace.error, "Unrelated error")
        workspace.setAutomaticPaste(false)
        delegate.applicationDidBecomeActive(activation)
        XCTAssertNil(workspace.permissionTask)
        XCTAssertEqual(opens, 1)
        let calls = try String(contentsOf: root.appendingPathComponent("calls"), encoding: .utf8)
        XCTAssertEqual(calls, "permissions --json --quiet --request paste\npermissions --json --quiet\npermissions --json --quiet\n")
    }

    func testSettingsButtonOnlyNavigatesForMissingAccess() async throws {
        let (workspace, _) = try fixture()
        var opens = 0
        workspace.openSettings = { _ in opens += 1; return true }
        workspace.pasteAccessWarning = .unavailable("Helper unavailable")
        workspace.openPasteSettings()
        XCTAssertEqual(opens, 0)
        workspace.pasteAccessWarning = .denied
        workspace.openPasteSettings()
        XCTAssertEqual(opens, 1)
        XCTAssertNil(workspace.permissionTask)
    }

    func testDisablingPasteInvalidatesPendingRequest() async throws {
        let (workspace, root) = try fixture()
        try respond(root, granted: false)
        workspace.openSettings = { _ in XCTFail("Cancelled request opened Settings"); return false }
        workspace.setAutomaticPaste(true)
        let pending = workspace.permissionTask
        workspace.setAutomaticPaste(false)
        await pending?.value
        XCTAssertNil(workspace.pasteAccessWarning)
    }
}
