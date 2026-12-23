import AppKit
import XCTest

extension NSWindow {
    /// AppKit buttons can synchronously track until mouse-up inside mouseDown.
    /// SwiftUI can also return immediately and expect a separate mouse-up.
    @MainActor
    func testClick(x: CGFloat, y: CGFloat) throws {
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        let down = try event(.leftMouseDown)
        let up = try event(.leftMouseUp)
        NSApp.postEvent(up, atStart: true)
        sendEvent(down)
        if NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast,
                           inMode: .eventTracking, dequeue: false)?.windowNumber == windowNumber {
            _ = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast,
                                inMode: .eventTracking, dequeue: true)
            sendEvent(up)
        }
    }
}
