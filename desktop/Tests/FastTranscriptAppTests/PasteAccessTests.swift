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
}
