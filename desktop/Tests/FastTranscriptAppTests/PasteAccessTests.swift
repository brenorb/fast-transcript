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
        var focus: pid_t? = 123
        let paste = DictationPaste(defaults: try defaults(), board: board, captureTarget: { { focus } },
            hasAccess: { granted }, requestAccess: { XCTFail() }, openSettings: { XCTFail() })
        paste.setEnabled(true)
        var sent: [pid_t] = []
        func deliver(_ flags: @escaping () -> CGEventFlags = { [] }) async -> Bool {
            paste.beginClip(shortcut: true)
            var posted = false
            XCTAssertTrue(paste.deliver("  Olá\nmundo! 🦀  ", modifiers: flags,
                post: { sent.append($0); return true }, onSent: { posted = true }))
            await paste.pending?.value
            return posted
        }
        let success = await deliver()
        XCTAssertTrue(success)
        XCTAssertEqual(board.string(forType: .string), "Olá mundo! 🦀")
        var held = true
        let changed = await deliver {
            if held { held = false; focus = nil; return .maskShift }
            return []
        }
        XCTAssertFalse(changed)
        focus = -1
        let invalid = await deliver()
        XCTAssertFalse(invalid)
        focus = 123
        granted = false
        let denied = await deliver()
        XCTAssertFalse(denied)
        XCTAssertTrue(paste.needsAccess)
        XCTAssertEqual(board.string(forType: .string), "Olá mundo! 🦀")
        granted = true
        let stale = await deliver {
            board.clearContents()
            board.setString("new clipboard", forType: .string)
            return []
        }
        XCTAssertFalse(stale)
        XCTAssertEqual(sent, [123])
    }

    func testPendingPasteCannotOutliveClipOrOptOut() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let paste = DictationPaste(defaults: try defaults(), board: board, captureTarget: { { 123 } },
            hasAccess: { true }, requestAccess: { XCTFail() }, openSettings: { XCTFail() })
        paste.setEnabled(true)
        for replace in [true, false] {
            paste.beginClip(shortcut: true)
            XCTAssertTrue(paste.deliver("first", modifiers: { [] }, post: { _ in XCTFail(); return false }, onSent: { XCTFail() }))
            let pending = try XCTUnwrap(paste.pending)
            if replace { paste.beginClip(shortcut: false) }
            else { paste.setEnabled(false); paste.setEnabled(true) }
            await pending.value
            XCTAssertTrue(pending.isCancelled)
            XCTAssertTrue(paste.deliver("second", post: { _ in XCTFail(); return false }, onSent: { XCTFail() }))
            XCTAssertNil(paste.pending)
            XCTAssertEqual(board.string(forType: .string), "second")
        }
    }
}
