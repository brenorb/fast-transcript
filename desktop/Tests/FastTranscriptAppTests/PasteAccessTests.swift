import AppKit
import XCTest
@testable import FastTranscriptApp

@MainActor
final class PasteAccessTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "com.brenorb.FastTranscript.NativeTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return defaults
    }

    func testOnlyExplicitDenialOpensSettingsAndRefreshNeverPrompts() async throws {
        var granted = false, opens = 0, requests = 0
        let store = try defaults()
        let paste = DictationPaste(defaults: store, hasAccess: { granted },
            requestAccess: { requests += 1 }, openSettings: { opens += 1 })
        paste.setEnabled(true)
        XCTAssertTrue(paste.needsAccess)
        XCTAssertTrue(DictationPaste(defaults: store).enabled)
        XCTAssertEqual(opens, 1)
        paste.refresh()
        XCTAssertEqual(opens, 1)
        paste.showSettings()
        XCTAssertEqual(opens, 2)
        granted = true
        paste.refresh()
        XCTAssertFalse(paste.needsAccess)
        paste.showSettings()
        paste.setEnabled(false)
        paste.setEnabled(true)
        XCTAssertEqual(opens, 2)
        XCTAssertEqual(requests, 1)
        granted = false
        paste.setEnabled(false)
        paste.refresh()
        XCTAssertFalse(paste.needsAccess)
    }

    func testGrantDuringRequestDoesNotOpenSettings() async throws {
        var granted = false
        let paste = DictationPaste(defaults: try defaults(), hasAccess: { granted },
            requestAccess: { granted = true }, openSettings: { XCTFail("Already granted") })
        paste.setEnabled(true)
        XCTAssertFalse(paste.needsAccess)
    }

    func testDeliveryRequiresUnchangedClipboardFocusAndGrantAfterRelease() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var granted = true
        let paste = DictationPaste(defaults: try defaults(), hasAccess: { granted },
            requestAccess: { XCTFail() }, openSettings: { XCTFail() })
        paste.setEnabled(true)
        let revision = try XCTUnwrap(DictationPaste.copy("  Olá\nmundo! 🦀  ", to: board))
        XCTAssertEqual(board.string(forType: .string), "Olá mundo! 🦀")
        let target: pid_t = 123
        var focus: pid_t? = target
        var sent: [pid_t] = []
        func deliver(_ flags: () -> CGEventFlags = { [] }) async -> Bool {
            await paste.paste(ifUnchanged: revision, target: { focus }, board: board,
                modifiers: flags, post: { sent.append($0); return true })
        }
        let success = await deliver()
        XCTAssertTrue(success)
        var held = true
        let changed = await deliver {
            if held { held = false; focus = nil; return .maskShift }
            return []
        }
        XCTAssertFalse(changed)
        focus = -1
        let invalid = await deliver()
        XCTAssertFalse(invalid)
        focus = target
        granted = false
        let denied = await deliver()
        XCTAssertFalse(denied)
        XCTAssertTrue(paste.needsAccess)
        XCTAssertEqual(board.string(forType: .string), "Olá mundo! 🦀")
        granted = true
        _ = DictationPaste.copy("new clipboard", to: board)
        let stale = await deliver()
        XCTAssertFalse(stale)
        XCTAssertEqual(sent, [target])
    }
}
