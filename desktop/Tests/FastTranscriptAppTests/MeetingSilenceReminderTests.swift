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

    private func press(_ title: String, x: CGFloat, in panel: NSPanel) throws {
        let content = try XCTUnwrap(panel.contentView)
        content.layoutSubtreeIfNeeded()
        // Some versions of SwiftUI back prominent buttons with NSButton.
        // AppKit tracks the physical pointer for those controls during a synthetic click.
        func nativeButton(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton,
               button.title == title || button.accessibilityLabel() == title ||
               button.convert(button.bounds, to: nil).contains(NSPoint(x: x, y: 40)) {
                return button
            }
            for child in view.subviews {
                if let match = nativeButton(child) { return match }
            }
            return nil
        }
        if let button = nativeButton(content) {
            XCTAssertTrue(button.isEnabled)
            button.performClick(nil)
        } else {
            try panel.testClick(x: x, y: 40)
        }
    }

    func testDesktopReplyAppliesOnlyToTheCurrentPrompt() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reminder = MeetingSilenceReminder(interval: .milliseconds(160))
        defer { reminder.cancel() }
        reminder.start(directory: directory) { XCTFail("Snooze must never end capture") }
        let panel = try await waitForPanel(reminder)
        let prompt = directory.appendingPathComponent(".quiet-reminder")
        let reply = directory.appendingPathComponent(".quiet-reply")
        let token = try Data(contentsOf: prompt)
        try Data(UUID().uuidString.utf8).write(to: reply)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(reminder.panel === panel)
        try token.write(to: reply, options: .atomic)
        let deadline = ContinuousClock.now + .seconds(3)
        while reminder.panel === panel && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let next = try await waitForPanel(reminder)
        XCTAssertFalse(next === panel)
        XCTAssertNotEqual(try Data(contentsOf: prompt), token)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reply.path))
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
        try press("Keep recording", x: 155, in: panel)
        let keepDeadline = ContinuousClock.now + .seconds(3)
        while reminder.panel === panel && ContinuousClock.now < keepDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(reminder.panel)
        XCTAssertEqual(controller.state, .recording)
        let next = try await waitForPanel(reminder)
        XCTAssertFalse(next === panel)
        try press("End and save meeting", x: 325, in: next)
        let deadline = ContinuousClock.now + .seconds(3)
        while stops == 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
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
