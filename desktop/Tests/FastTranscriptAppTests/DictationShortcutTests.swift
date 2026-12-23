import AppKit
import Carbon
import XCTest
@testable import FastTranscriptApp

@MainActor
final class DictationShortcutTests: XCTestCase {
    func testCarbonRegistrationDeduplicatesPressAndReleasesChord() async throws {
        _ = NSApplication.shared
        var edges: [Bool] = []
        var shortcut: DictationShortcut? = DictationShortcut { edges.append($0) }
        let chord = try XCTUnwrap(shortcut?.label)
        try sendShortcutEdge(pressed: true)
        try sendShortcutEdge(pressed: true)
        try sendShortcutEdge(pressed: false)
        XCTAssertEqual(edges, [true, false])
        shortcut = nil
        let replacement = DictationShortcut { _ in }
        XCTAssertEqual(replacement?.label, chord)
    }

    func testWorkspacePublishesOnlyItsRegisteredChord() async throws {
        _ = NSApplication.shared
        let workspace = Workspace()
        XCTAssertNil(workspace.shortcutLabel)
        XCTAssertFalse(workspace.shortcutAttempted)
        workspace.registerDictationShortcut(using: { _ in nil })
        XCTAssertTrue(workspace.shortcutAttempted)
        XCTAssertNil(workspace.shortcutLabel)
        workspace.registerDictationShortcut()
        let label = try XCTUnwrap(workspace.shortcutLabel)
        workspace.registerDictationShortcut()
        XCTAssertEqual(workspace.shortcutLabel, label)
        workspace.prepareToQuit()
        XCTAssertNil(workspace.shortcutLabel)
        workspace.registerDictationShortcut()
        XCTAssertNil(workspace.shortcutLabel)
    }
}

// Dispatch only to this test process, without posting system keystrokes.
@MainActor
func sendShortcutEdge(pressed: Bool) throws {
    let kind = pressed ? kEventHotKeyPressed : kEventHotKeyReleased
    var ref: EventRef?
    let status = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind),
        GetCurrentEventTime(), 0, &ref)
    XCTAssertEqual(status, noErr)
    let event = try XCTUnwrap(ref)
    defer { ReleaseEvent(event) }
    var id = EventHotKeyID(signature: 0x66736370, id: 1)
    XCTAssertEqual(SetEventParameter(event, EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id), noErr)
    XCTAssertEqual(SendEventToEventTarget(event, GetApplicationEventTarget()), noErr)
}
