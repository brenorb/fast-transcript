import AppKit
import FastTranscriptClient
import SwiftUI
import XCTest
@testable import FastTranscriptApp

@MainActor
final class MeetingWarningTests: XCTestCase {
    private let example = #"""
    {"state":"stopped","sample_rate":8000,"track_frames":[30000000,30000000],"route_interruptions":[
        {"track":"microphone","reason":"default audio device or hardware format changed","last_audio_end_frame":12000,
         "detected_frame":12800,"resume_frame":18000,"resolution":"reconnected"},
        {"track":"system","reason":"USB device removed","last_audio_end_frame":28800000,
         "resolved_frame":30000000,"resolution":"stopped_during_reconnect"}
    ]}
    """#

    private func manifest(_ json: String) throws -> MeetingManifest {
        try JSONDecoder().decode(MeetingManifest.self, from: Data(json.utf8))
    }

    func testEverySourceHasItsOwnRangeOutcomeAndRemedy() throws {
        let warnings = MeetingWarning.saved(try manifest(example))
        XCTAssertEqual(warnings.count, 2)
        let first = try XCTUnwrap(warnings.first)
        XCTAssertEqual(first.title, "Microphone reconnected · 00:01.500–00:02.250")
        XCTAssertEqual(first.seconds, 1.5)
        XCTAssertTrue(first.reason.contains("device"))
        XCTAssertTrue(first.action.contains("another recording"))
        let last = try XCTUnwrap(warnings.last)
        XCTAssertTrue(last.title.contains("before system audio reconnected"))
        XCTAssertTrue(last.title.contains("1:00:00.000–1:02:30.000"))
        XCTAssertEqual(last.reason, "USB device removed")
    }

    func testOverlapIdleOutputAndUnfinishedRecordings() throws {
        let data = #"""
        {"state":"interrupted","track_frames":[24000,0],"sample_rate":16000,"route_interruptions":[
            {"track":"microphone","reason":"changed","last_audio_end_frame":16000,"detected_frame":20000,"resume_frame":15000,"resolution":"reconnected"},
            {"track":"system","reason":"idle","last_audio_end_frame":0,"resolved_frame":24000,"resolution":"no_post_route_audio"},
            {"track":"system","reason":"unavailable"}
        ]}
        """#
        let reports = MeetingWarning.saved(try manifest(data))
        XCTAssertEqual(reports.count, 4)
        XCTAssertTrue(reports[0].reason.contains("Microphone ends at 00:01.500. System audio ends at 00:00.000."))
        XCTAssertTrue(reports[1].title.contains("detected at 00:01.250"))
        XCTAssertTrue(reports[1].action.contains("No gap"))
        XCTAssertTrue(reports[2].title.contains("No system audio"))
        XCTAssertTrue(reports[3].title.contains("time unavailable"))
        XCTAssertNil(reports[3].seconds)
        let legacy = try manifest(#"{"state":"interrupted","track_frames":[8,9]}"#)
        XCTAssertTrue(MeetingWarning.saved(legacy)[0].reason.contains("frame 8"))
        XCTAssertNil(MeetingWarning.saved(legacy)[0].seconds)
    }

    func testLiveWarningDismissalAndFinalReportLifecycle() throws {
        let meeting = MeetingController()
        XCTAssertTrue(meeting.beginAutomatic(stop: {}, cancel: {}))
        func send(_ type: String, _ payload: String) throws {
            let json = #"{"version":1,"sequence":0,"type":"\#(type)","data":\#(payload)}"#
            meeting.receiveAutomatic(try JSONDecoder().decode(MeetingEvent.self, from: Data(json.utf8)))
        }
        let loss = #"{"state":"reconnecting","track":"microphone","reason":"USB disconnected"}"#
        try send("source_status", loss)
        XCTAssertEqual(meeting.coverageWarnings.first?.reason, "USB disconnected")
        XCTAssertTrue(try XCTUnwrap(meeting.coverageWarnings.first).action.contains("Input"))
        meeting.dismissCoverage()
        try send("source_status", loss)
        XCTAssertTrue(meeting.coverageWarnings.isEmpty)
        try send("source_status", #"{"state":"receiving","track":"microphone"}"#)
        try send("source_status", loss)
        XCTAssertEqual(meeting.coverageWarnings.count, 1)
        try send("source_status", #"{"state":"receiving","track":"microphone"}"#)
        XCTAssertTrue(meeting.coverageWarnings.isEmpty)
        try send("speaker_status", #"{"message":"Speaker model missing"}"#)
        XCTAssertEqual(meeting.recognitionWarning?.reason, "Speaker model missing")
        meeting.recognitionWarning = nil
        try send("source_status", loss)
        try send("saved", #"{"manifest":\#(example)}"#)
        XCTAssertEqual(meeting.coverageWarnings, try MeetingWarning.saved(manifest(example)))
        meeting.dismissCoverage()
        try send("completed", #"{"result":{"text":"hello","meeting":\#(example)}}"#)
        meeting.finishAutomatic()
        XCTAssertTrue(meeting.coverageWarnings.isEmpty)
        XCTAssertEqual(meeting.manifest, try manifest(example))
        meeting.clearPresentation()
        meeting.manifest = try manifest(example)
        XCTAssertEqual(meeting.coverageWarnings.count, 2)
        meeting.clearPresentation()
        XCTAssertTrue(meeting.coverageWarnings.isEmpty)
    }

    func testRecognitionFailureGivesTheReportedCauseAndNextStep() throws {
        let meeting = MeetingController()
        XCTAssertTrue(meeting.beginAutomatic(stop: {}, cancel: {}))
        let event = #"""
        {"version":1,"sequence":0,"type":"recognition_error","data":{"message":"Model missing","recording_continues":true}}
        """#
        meeting.receiveAutomatic(try JSONDecoder().decode(MeetingEvent.self, from: Data(event.utf8)))
        let warning = try XCTUnwrap(meeting.recognitionWarning)
        XCTAssertEqual(warning.reason, "Model missing")
        XCTAssertTrue(warning.action.contains("Transcribe saved audio"))
        meeting.endAutomatic(error: "Model missing")
        XCTAssertNil(meeting.recognitionWarning)
    }

    func testMinimumWindowAndNearbyText() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        workspace.sourceTitle = "Weekly review"
        workspace.status = "Saved meeting opened"
        workspace.completedURL = URL(fileURLWithPath: "/fixture/transcript.json")
        workspace.transcript = "Can we ship the update on Friday? Yes. Can we ship the update on Friday?"
        workspace.meeting.manifest = try manifest(example)
        let paragraphs = #"[{"start_s":0,"end_s":0.5,"text":"Can we ship the update on Friday?","speaker":"María 🎤"},{"start_s":1,"end_s":2,"text":"Yes. Can we ship the update on Friday?","speaker":"João"}]"#
        workspace.meetingParagraphs = try JSONDecoder().decode([TranscriptSegment].self, from: Data(paragraphs.utf8))
        let host = NSHostingView(rootView: ContentView(workspace: workspace).frame(width: 720, height: 500))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        let reader = try XCTUnwrap(workspace.find.reader)
        let scroll = try XCTUnwrap(reader.enclosingScrollView)
        XCTAssertGreaterThan(scroll.bounds.height, 200)
        // Send native clicks only to this offscreen window.
        func click(_ x: CGFloat, _ y: CGFloat) throws {
            let point = NSPoint(x: x, y: 500 - y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                window.sendEvent(event)
            }
        }
        let top = scroll.convert(scroll.bounds, to: host).minY
        // The jump button is in the last row of the banner, above the divider.
        try click(110, top - 36)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(reader.selectedRange(), (reader.string as NSString).range(of: "Yes. Can we ship the update on Friday?", options: .backwards))
        try click(host.bounds.width - 46, 74) // Dismiss
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(workspace.meeting.coverageWarnings.isEmpty)
        XCTAssertGreaterThan(scroll.bounds.height, 350)
    }
}
