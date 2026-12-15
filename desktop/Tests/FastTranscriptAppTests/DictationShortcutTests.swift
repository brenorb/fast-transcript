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
        let chord = try XCTUnwrap(shortcut?.register())
        // Dispatch only to this test process, without posting system keystrokes.
        for kind in [kEventHotKeyPressed, kEventHotKeyPressed, kEventHotKeyReleased] {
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
        XCTAssertEqual(edges, [true, false])
        shortcut = nil
        let replacement = DictationShortcut { _ in }
        XCTAssertEqual(replacement.register(), chord)
    }
}
