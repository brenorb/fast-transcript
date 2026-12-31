import AppKit
import FastTranscriptClient
import SwiftUI
import XCTest
@testable import FastTranscriptApp

@MainActor
final class TranscriptReaderTests: XCTestCase {
    private final class Fixture: ObservableObject {
        @Published var rows = 100
        @Published var live = true
        @Published var width: CGFloat = 500
    }

    private struct HostedReader: View {
        @ObservedObject var fixture: Fixture
        var body: some View {
            TranscriptReader(initiallyFollowing: true, liveMeeting: fixture.live) {
                Text((0..<fixture.rows).map { "Transcript line \($0)" }.joined(separator: "\n"))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .frame(width: fixture.width, height: 240)
        }
    }

    private func findScroll(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap(findScroll).first
    }

    func testNativeViewportFollowsDetachesAndReattachesWithGrowingText() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fixture = Fixture()
        let host = NSHostingView(rootView: HostedReader(fixture: fixture))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 240), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func wait(line: UInt = #line, _ condition: () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(5)
            while !condition() {
                host.layoutSubtreeIfNeeded()
                guard Date() < deadline else { XCTFail("Reader did not reach expected position", line: line); return }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        host.layoutSubtreeIfNeeded()
        try await wait { findScroll(host) != nil }
        let scroll = try XCTUnwrap(findScroll(host))
        func height() -> CGFloat { scroll.documentView?.frame.height ?? 0 }
        func atBottom() -> Bool { height() > 300 && scroll.contentView.bounds.maxY >= height() - 12 }
        try await wait { atBottom() }
        scroll.scrollerStyle = .legacy
        fixture.width = 480
        try await Task.sleep(for: .milliseconds(100))
        let original = scroll.contentView.bounds.origin.y
        for rows in [97, 99, 96, 100] {
            fixture.rows = rows
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(scroll.contentView.bounds.origin.y, original, accuracy: 1)
        }
        // Move the clip view after growth was laid out but before any queued
        // automatic scroll can run.
        let beforeQueuedGrowth = height()
        let document = try XCTUnwrap(scroll.documentView)
        @MainActor final class Gesture {
            var applied = false
        }
        let gesture = Gesture()
        let previouslyPosting = document.postsFrameChangedNotifications
        document.postsFrameChangedNotifications = true
        // Publishing rows may defer layout until the next run-loop turn. Move
        // synchronously on the first actual growth, ahead of the queued follow.
        let observer = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: document, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                guard document.frame.height > beforeQueuedGrowth,
                      !gesture.applied else { return }
                gesture.applied = true
                scroll.contentView.scroll(to: NSPoint(x: 0, y: original - 1))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
        do {
            defer {
                NotificationCenter.default.removeObserver(observer)
                document.postsFrameChangedNotifications = previouslyPosting
            }
            fixture.rows += 4
            try await wait { height() > beforeQueuedGrowth && gesture.applied }
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(scroll.contentView.bounds.minY, original - 1, accuracy: 0.5)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: height() - scroll.contentView.bounds.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(100))
        let start = scroll.contentView.bounds.minY
        // A trackpad starts with small deltas. A new line can arrive before
        // SwiftUI has reported even the first change of scroll position.
        for step in 1...8 {
            let y = start - CGFloat(step * 2)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
            fixture.rows = step.isMultiple(of: 2) ? 98 : 105 + step
            try await Task.sleep(for: .milliseconds(60))
            XCTAssertEqual(scroll.contentView.bounds.minY, y, accuracy: 1, "Reading interrupted at step \(step)")
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 100)); scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(100))
        let earlier = scroll.contentView.bounds.origin.y
        let oldHeight = height()
        fixture.rows += 20
        try await wait { height() > oldHeight }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(scroll.contentView.bounds.origin.y, earlier, accuracy: 2, "New text must not pull an earlier passage away")
        scroll.contentView.scroll(to: NSPoint(x: 0, y: height() - scroll.contentView.bounds.height)); scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(100))
        let beforeGrowth = height()
        fixture.rows += 20
        try await wait { height() > beforeGrowth && atBottom() }
        func jumpButton(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.accessibilityIdentifier() == "jumpToLive" { return button }
            return view.subviews.lazy.compactMap(jumpButton).first
        }
        XCTAssertNil(jumpButton(host))
        let retained = height()
        fixture.rows -= 5
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(atBottom())
        scroll.contentView.scroll(to: NSPoint(x: 0, y: scroll.contentView.bounds.minY - 36))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await wait { jumpButton(host) != nil }
        XCTAssertFalse(atBottom())
        try XCTUnwrap(jumpButton(host)).performClick(nil)
        try await wait { atBottom() && jumpButton(host) == nil }
        XCTAssertLessThan(height(), retained)
        let resumedHeight = height()
        fixture.rows += 10
        try await wait { height() > resumedHeight && atBottom() }
        let beforeLargeCorrection = height()
        fixture.rows -= 25
        try await Task.sleep(for: .milliseconds(100))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 100))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await wait { jumpButton(host) != nil }
        try XCTUnwrap(jumpButton(host)).performClick(nil)
        try await wait { atBottom() && height() < beforeLargeCorrection - scroll.contentView.bounds.height }
        fixture.rows += 25
        try await wait { atBottom() && height() > resumedHeight }
        fixture.live = false
        fixture.rows = 100
        try await wait { height() < beforeGrowth }
    }

    func testScrollingThroughLongMeetingWhileLastParagraphChanges() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workspace = Workspace()
        workspace.meeting.state = .recording
        workspace.transcript = "Meeting in progress"
        func paragraph(_ index: Int) throws -> TranscriptSegment {
            let text = String(repeating: "Meeting notes and decisions. ", count: (index % 9) + 1)
            let data = try JSONSerialization.data(withJSONObject: [
                "speaker": "Speaker \(index % 2)", "text": text, "start_s": index, "end_s": index + 1
            ])
            return try JSONDecoder().decode(TranscriptSegment.self, from: data)
        }
        workspace.meetingParagraphs = try (0..<120).map(paragraph)
        let host = NSHostingView(rootView: ContentView(workspace: workspace).frame(width: 720, height: 500))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        let scroll = try XCTUnwrap(findScroll(host))
        let clip = scroll.contentView
        XCTAssertGreaterThan(clip.bounds.minY, 2000)
        XCTAssertEqual(clip.bounds.maxY, try XCTUnwrap(scroll.documentView).frame.height, accuracy: 1)
        for step in 1...24 {
            host.layoutSubtreeIfNeeded()
            let y = clip.bounds.minY - (step < 4 ? 2 : 65)
            clip.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
            XCTAssertEqual(clip.bounds.minY, y, accuracy: 1, "Input at step \(step)")
            // Keep the first small deltas concurrent with the edit. For later
            // page motion, flush the scroll layout before the next text change.
            if step >= 4 { host.layoutSubtreeIfNeeded() }
            workspace.meetingParagraphs[119] = try paragraph(step)
            try await Task.sleep(for: .milliseconds(45))
            XCTAssertEqual(clip.bounds.minY, y, accuracy: 1, "Movement at step \(step)")
        }
    }

    func testNewTextFollowsUntilScrolledUpAndReattachesAtBottom() {
        var position = TranscriptScrollState(following: true)
        XCTAssertTrue(position.observe(.init(originY: 0, contentHeight: 800, viewportHeight: 300)))
        XCTAssertFalse(position.observe(.init(originY: -500, contentHeight: 800, viewportHeight: 300)))
        XCTAssertTrue(position.following)
        XCTAssertFalse(position.observe(.init(originY: -300, contentHeight: 800, viewportHeight: 300)))
        XCTAssertFalse(position.following)
        XCTAssertFalse(position.observe(.init(originY: -300, contentHeight: 900, viewportHeight: 300)))
        XCTAssertFalse(position.observe(.init(originY: -450, contentHeight: 900, viewportHeight: 300)))
        XCTAssertFalse(position.following)
        XCTAssertFalse(position.observe(.init(originY: -600, contentHeight: 900, viewportHeight: 300)))
        XCTAssertTrue(position.following)
        XCTAssertTrue(position.observe(.init(originY: -600, contentHeight: 1000, viewportHeight: 300)))
    }

    func testPropertyGrowthDoesNotDetachAndReviewDoesNotJump() {
        for index in 1...1000 {
            let viewport = CGFloat(200 + index % 300)
            let height = viewport + CGFloat(300 + index)
            let offset = viewport - height
            var position = TranscriptScrollState(following: true)
            XCTAssertTrue(position.observe(.init(originY: 0, contentHeight: height, viewportHeight: viewport)))
            _ = position.observe(.init(originY: offset, contentHeight: height, viewportHeight: viewport))
            let growing = height + 100
            XCTAssertTrue(position.observe(.init(originY: offset, contentHeight: growing, viewportHeight: viewport)))
            // Scrolling up while text also grows must still detach.
            XCTAssertFalse(position.observe(.init(originY: offset + 100, contentHeight: growing + 50, viewportHeight: viewport)))
            XCTAssertFalse(position.following)
            for extra in 1...5 {
                XCTAssertFalse(position.observe(.init(originY: offset + 100, contentHeight: growing + CGFloat(extra * 100), viewportHeight: viewport)))
            }
            let endHeight = growing + 500
            _ = position.observe(.init(originY: viewport - endHeight, contentHeight: endHeight, viewportHeight: viewport))
            XCTAssertTrue(position.following)
        }
    }

    func testSavedDocumentStartsAtTopAndInvalidGeometryCannotChangeState() {
        var position = TranscriptScrollState(following: false)
        XCTAssertFalse(position.observe(.init(originY: 0, contentHeight: 800, viewportHeight: 300)))
        XCTAssertFalse(position.following)
        XCTAssertFalse(position.observe(.init(originY: .nan, contentHeight: 800, viewportHeight: 300)))
        XCTAssertFalse(position.observe(.init(originY: 0, contentHeight: 0, viewportHeight: 0)))
        XCTAssertFalse(position.following)
    }

    func testSlowFractionalScrollingStillDetaches() {
        var position = TranscriptScrollState(following: true)
        _ = position.observe(.init(originY: -500, contentHeight: 800, viewportHeight: 300))
        for step in 1...80 {
            _ = position.observe(.init(originY: -500 + CGFloat(step) * 0.25, contentHeight: 800, viewportHeight: 300))
        }
        XCTAssertFalse(position.following)
    }

    func testFirstPixelPausesUntilReaderActuallyReturnsToEnd() {
        var state = TranscriptScrollState(following: true)
        _ = state.observe(.init(originY: -500, contentHeight: 800, viewportHeight: 300))
        XCTAssertFalse(state.observe(.init(originY: -499, contentHeight: 800, viewportHeight: 300)))
        XCTAssertFalse(state.following)
        XCTAssertFalse(state.observe(.init(originY: -499, contentHeight: 840, viewportHeight: 300)))
        _ = state.observe(.init(originY: -539, contentHeight: 840, viewportHeight: 300))
        XCTAssertFalse(state.following)
        _ = state.observe(.init(originY: -540, contentHeight: 840, viewportHeight: 300))
        XCTAssertTrue(state.following)
    }

    func testReboundAfterBottomOverscrollDoesNotPauseOnGrowth() {
        var state = TranscriptScrollState(following: true)
        _ = state.observe(.init(originY: -520, contentHeight: 800, viewportHeight: 300))
        XCTAssertTrue(state.observe(.init(originY: -500, contentHeight: 840, viewportHeight: 300)))
        XCTAssertTrue(state.following)
    }
}
