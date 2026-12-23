import AppKit
import FastTranscriptClient
import XCTest
@testable import FastTranscriptApp

@MainActor
final class MeetingSilenceReminderTests: XCTestCase {
    private func send(_ controller: MeetingController, _ type: String, _ data: String = "{}") throws {
        let json = #"{"version":1,"sequence":0,"type":"\#(type)","data":\#(data)}"#
        controller.receiveAutomatic(try JSONDecoder().decode(MeetingEvent.self, from: Data(json.utf8)))
    }

    private func waitForPanel(_ reminder: MeetingSilenceReminder) async throws -> NSPanel {
        let deadline = ContinuousClock.now + .seconds(3)
        while reminder.panel == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        return try XCTUnwrap(reminder.panel)
    }

    private func click(_ panel: NSPanel, x: CGFloat) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 40),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            panel.sendEvent(event)
        }
    }

    func testPromptRepeatsOnKeepAndFinishesOnlyOnExplicitStop() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        XCTAssertEqual(MeetingSilenceReminder.interval, .seconds(300))
        let reminder = MeetingSilenceReminder(interval: .milliseconds(180))
        let controller = MeetingController(reminder: reminder)
        defer { reminder.cancel() }
        var stops = 0
        XCTAssertTrue(controller.beginAutomatic(stop: { stops += 1 }, cancel: { XCTFail("Must finish normally") }))
        try send(controller, "recording")
        let panel = try await waitForPanel(reminder)
        XCTAssertEqual(stops, 0)
        XCTAssertFalse(panel.hidesOnDeactivate)
        try click(panel, x: 155)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(reminder.panel)
        XCTAssertEqual(controller.state, .recording)
        let next = try await waitForPanel(reminder)
        XCTAssertFalse(next === panel)
        try click(next, x: 325)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(controller.state, .finishing)
        XCTAssertNil(reminder.panel)
        XCTAssertEqual(stops, 1)
    }

    func testSpeechOnEitherTrackClosesPromptButRevisionsDoNot() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let reminder = MeetingSilenceReminder(interval: .milliseconds(100))
        defer { reminder.cancel() }
        let controller = MeetingController(reminder: reminder)
        XCTAssertTrue(controller.beginAutomatic(stop: {}, cancel: {}))
        try send(controller, "recording")
        for (index, track) in ["Microphone", "System"].enumerated() {
            _ = try await waitForPanel(reminder)
            let payload = #"{"segments":[{"start_s":0,"end_s":\#(index+1),"text":"Hello","speaker":"\#(track)"}]}"#
            try send(controller, "update", payload)
            XCTAssertNil(reminder.panel)
            let panel = try await waitForPanel(reminder)
            try send(controller, "update", payload)
            try send(controller, "update", #"{"text":"","segments":[]}"#)
            XCTAssertTrue(reminder.panel === panel)
        }
        controller.endAutomatic()
        XCTAssertNil(reminder.panel)
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertNil(reminder.panel)
    }
}
