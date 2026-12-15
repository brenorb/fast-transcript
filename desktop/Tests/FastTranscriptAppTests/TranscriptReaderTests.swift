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

    func testNativeViewportFollowsDetachesAndReattachesWithGrowingText() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fixture = Fixture()
        let host = NSHostingView(rootView: HostedReader(fixture: fixture))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 240), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func findScroll(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(findScroll).first
        }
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
        for step in 1...40 {
            _ = position.observe(.init(originY: -500 + CGFloat(step) * 0.5, contentHeight: 800, viewportHeight: 300))
        }
        XCTAssertFalse(position.following)
    }
}
