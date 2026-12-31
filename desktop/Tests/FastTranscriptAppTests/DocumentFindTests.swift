import AVFoundation
import AppKit
import FastTranscriptClient
import SwiftUI
import XCTest
@testable import FastTranscriptApp

@MainActor
final class DocumentFindTests: XCTestCase {
    func testPlaybackOfSpeechAndAdjacentCues() throws {
        let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let source = root.appendingPathComponent("experiments/transcription_benchmarks/audio/audio_15s_16k_mono.wav")
        let player = try AVAudioPlayer(data: Data(contentsOf: source))
        player.volume = 0
        player.enableRate = true
        player.rate = 1.5
        XCTAssertEqual(player.duration, 15, accuracy: 0.01)
        player.currentTime = 5
        let cues = try JSONDecoder().decode([TranscriptSegment].self, from: Data(#"[{"start_s":0,"end_s":5,"text":"First"},{"start_s":5,"end_s":15,"text":"Second"}]"#.utf8))
        let find = DocumentFind()
        let reader = NSTextView()
        find.reader = reader
        find.available = true
        reader.textStorage?.setAttributedString(SearchableDocument(text: "", paragraphs: cues, find: find).render())
        find.showNearbyText(player.currentTime)
        XCTAssertEqual(find.selectedTime, 5)
    }

    func testPlaybackSelectionUsesSourceTimeEvenWithRepeatedText() throws {
        let rows = try JSONDecoder().decode([TranscriptSegment].self, from: Data(#"[{"start_s":4.5,"end_s":7,"text":"Olá ✍️","speaker":"Ana"},{"start_s":90,"end_s":94,"text":"Olá ✍️","speaker":"Ben"}]"#.utf8))
        let find = DocumentFind()
        let reader = NSTextView()
        find.reader = reader
        find.available = true
        reader.textStorage?.setAttributedString(SearchableDocument(text: "", paragraphs: rows, find: find).render())
        find.showNearbyText(91)
        XCTAssertEqual(find.selectedTime, 90)
        XCTAssertEqual(find.passage(at: 4.5), 4.5)
        XCTAssertNil(find.passage(at: 40))
    }

    func testSavedMeetingKeepsStableLayoutWhileScrollingBothWays() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        workspace.completedURL = URL(fileURLWithPath: "/tmp/meeting/transcript.json")
        workspace.transcript = "Saved meeting"
        let rows = (0..<1200).map { index in
            ["speaker": "Speaker \(index % 3)", "start_s": index, "end_s": index + 1,
             "text": String(repeating: "Reunião com vários participantes. ", count: index % 13 + 1)] as [String: Any]
        }
        workspace.meetingParagraphs = try JSONDecoder().decode([TranscriptSegment].self,
            from: JSONSerialization.data(withJSONObject: rows))
        let host = NSHostingView(rootView: ContentView(workspace: workspace).frame(width: 920, height: 660))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 660),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        let reader = try XCTUnwrap(workspace.find.reader)
        let scroll = try XCTUnwrap(reader.enclosingScrollView)
        let clip = scroll.contentView
        let height = reader.frame.height
        XCTAssertGreaterThan(height, 50000)
        let distance = height - clip.bounds.height
        var drift: CGFloat = 0
        var jump: CGFloat = 0
        for step in 0...40 {
            let y = (distance * CGFloat(20 - abs(20 - step)) / 20).rounded(.down)
            clip.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
            reader.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(16))
            drift = max(drift, abs(reader.frame.height - height))
            jump = max(jump, abs(clip.bounds.minY - y))
        }
        XCTAssertLessThanOrEqual(drift, 1)
        XCTAssertLessThanOrEqual(jump, 1)
        host.rootView = ContentView(workspace: workspace).frame(width: 720, height: 660)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertGreaterThan(reader.frame.height, height)
        XCTAssertEqual(reader.frame.width, clip.bounds.width, accuracy: 1)
        reader.scrollRangeToVisible(NSRange(location: reader.string.utf16.count - 1, length: 1))
        XCTAssertGreaterThan(clip.bounds.maxY, reader.frame.height - 100)
        host.rootView = ContentView(workspace: workspace).frame(width: 920, height: 660)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(reader.frame.height, height, accuracy: 1)

        // Keep the first visible line when just the viewport height changes.
        clip.scroll(to: NSPoint(x: 0, y: 400))
        scroll.reflectScrolledClipView(clip)
        for viewportHeight: CGFloat in [530, 660] {
            host.rootView = ContentView(workspace: workspace).frame(width: 920, height: viewportHeight)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertEqual(clip.bounds.minY, 400, accuracy: 1)
            XCTAssertEqual(reader.frame.height, height, accuracy: 1)
        }
    }

    func testReaderSelectionAndRegeneratedNotes() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        workspace.completedURL = URL(fileURLWithPath: "/tmp/meeting/transcript.json")
        workspace.transcript = "First second"
        let data = #"[{"start_s":0,"end_s":1,"speaker":"A","text":"First"},{"start_s":1,"end_s":2,"speaker":"B","text":"second"}]"#
        workspace.meetingParagraphs = try JSONDecoder().decode([TranscriptSegment].self, from: Data(data.utf8))
        let host = NSHostingView(rootView: ContentView(workspace: workspace).frame(width: 720, height: 500))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let reader = try XCTUnwrap(workspace.find.reader)
        XCTAssertFalse(reader.isEditable)
        let scroll = try XCTUnwrap(reader.enclosingScrollView)
        XCTAssertGreaterThanOrEqual(reader.frame.height, scroll.contentSize.height)
        XCTAssertTrue(reader.isSelectable && reader.usesFindBar && reader.isIncrementalSearchingEnabled)
        XCTAssertEqual(reader.string, "A\nFirst\nB\nsecond")
        reader.selectAll(nil)
        XCTAssertEqual(reader.selectedRange().length, reader.string.utf16.count)
        workspace.notes = "Original"
        workspace.pane = .notes
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(workspace.find.reader?.string, "Original")
        workspace.notes = "Revised"
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(workspace.find.reader?.string, "Revised")
        XCTAssertTrue(workspace.find.available)
        workspace.showingHome = true
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(workspace.find.available)
    }
}
