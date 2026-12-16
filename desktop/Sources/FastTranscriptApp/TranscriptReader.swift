import SwiftUI

struct TranscriptScrollMetrics: Equatable {
    var originY: CGFloat
    var contentHeight: CGFloat
    var viewportHeight: CGFloat

    // Springing back from below the last line is not a scroll toward earlier text.
    private static let rounding: CGFloat = 0.25
    private var offset: CGFloat { min(max(0, -originY), max(0, contentHeight - viewportHeight)) }
    var atBottom: Bool { originY + contentHeight <= viewportHeight + Self.rounding }

    func movedUp(to currentOffset: CGFloat) -> Bool {
        max(0, currentOffset) < offset
    }
}

/// Presentation state only; transcript content and paragraph policy stay in Rust.
struct TranscriptScrollState {
    var following: Bool
    private var previous: TranscriptScrollMetrics?

    init(following: Bool) { self.following = following }

    mutating func observe(_ metrics: TranscriptScrollMetrics) -> Bool {
        guard metrics.originY.isFinite, metrics.contentHeight.isFinite,
              metrics.viewportHeight.isFinite, metrics.contentHeight > 0,
              metrics.viewportHeight > 0 else { return false }
        let atBottom = metrics.atBottom
        let changed = previous == nil || previous?.contentHeight != metrics.contentHeight
            || previous?.viewportHeight != metrics.viewportHeight
        if let previous {
            // Small trackpad movements are intentional, even next to the last line.
            if !atBottom && previous.movedUp(to: -metrics.originY) { following = false }
            else if atBottom && metrics.originY < previous.originY { following = true }
        }
        previous = metrics
        return following && changed && !atBottom
    }
}

// SwiftUI can publish the next geometry sample after a queued follow runs.
// Consult the live clip view as well, without intercepting any scroll events.
private struct TranscriptEnd: NSViewRepresentable {
    final class Probe {
        weak var marker: NSView?
        func movedUp(since metrics: TranscriptScrollMetrics) -> Bool {
            guard let scroll = marker?.enclosingScrollView, let document = scroll.documentView else { return false }
            let clip = scroll.contentView.bounds
            // A resize can clamp the offset while the reader is still at the end.
            let current = TranscriptScrollMetrics(originY: -clip.minY, contentHeight: document.frame.height,
                                                  viewportHeight: clip.height)
            return !current.atBottom && metrics.movedUp(to: clip.minY)
        }
    }

    let probe: Probe
    func makeNSView(context: Context) -> NSView {
        let marker = NSView()
        probe.marker = marker
        return marker
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

private struct TranscriptScrollPreference: PreferenceKey {
    static var defaultValue: TranscriptScrollMetrics? { nil }
    static func reduce(value: inout TranscriptScrollMetrics?, nextValue: () -> TranscriptScrollMetrics?) {
        value = nextValue() ?? value
    }
}

private struct JumpToLiveButton: NSViewRepresentable {
    let action: () -> Void

    final class Control: NSButton {
        var resume: (() -> Void)?
        @objc func jump() { resume?() }
    }

    func makeNSView(context: Context) -> Control {
        let button = Control(title: "Jump to live", target: nil, action: #selector(Control.jump))
        button.target = button
        button.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.setAccessibilityIdentifier("jumpToLive")
        button.toolTip = "Return to the newest words and follow new speech."
        return button
    }

    func updateNSView(_ button: Control, context: Context) {
        button.resume = action
    }
}

struct TranscriptReader<Content: View>: View {
    private let content: Content
    private let liveMeeting: Bool
    @State private var retainedHeight: CGFloat = 0
    @State private var measuredSize: CGSize = .zero
    @State private var position: TranscriptScrollState
    @State private var probe = TranscriptEnd.Probe()
    @State private var coordinateSpace = UUID()
    private let bottom = "transcript-bottom"

    init(initiallyFollowing: Bool, liveMeeting: Bool = false, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.liveMeeting = liveMeeting
        _position = State(initialValue: TranscriptScrollState(following: initiallyFollowing))
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        content
                        TranscriptEnd(probe: probe).frame(height: 1).id(bottom)
                    }
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                        guard liveMeeting else { return }
                        retainedHeight = size.width == measuredSize.width
                            ? max(retainedHeight, size.height) : size.height
                        measuredSize = size
                    }
                    // Passive corrections leave space until the next words arrive.
                    .frame(minHeight: liveMeeting ? retainedHeight : 0, alignment: .top)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: TranscriptScrollPreference.self,
                                value: TranscriptScrollMetrics(
                                    originY: geometry.frame(in: .named(coordinateSpace)).minY,
                                    contentHeight: geometry.size.height,
                                    viewportHeight: viewport.size.height))
                        }
                    }
                }
                .coordinateSpace(name: coordinateSpace)
                .accessibilityIdentifier("transcriptReader")
                .accessibilityValue(position.following ? "Following transcript" : "Reading earlier text")
                .help("New text follows automatically. Scroll up to read earlier text; return to the bottom to follow again.")
                .overlay(alignment: .bottomTrailing) {
                    if liveMeeting && !position.following {
                        JumpToLiveButton {
                            // Explicit navigation targets the real last line.
                            // Discard both the blank space and its old scroll offset.
                            retainedHeight = measuredSize.height
                            position = TranscriptScrollState(following: true)
                            DispatchQueue.main.async {
                                guard position.following else { return }
                                proxy.scrollTo(bottom, anchor: .bottom)
                            }
                        }
                        .fixedSize()
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                        .padding(16)
                    }
                }
                .onPreferenceChange(TranscriptScrollPreference.self) { metrics in
                    guard let metrics, position.observe(metrics) else { return }
                    DispatchQueue.main.async {
                        guard position.following else { return }
                        if probe.movedUp(since: metrics) {
                            position.following = false
                            return
                        }
                        proxy.scrollTo(bottom, anchor: .bottom)
                    }
                }
            }
        }
    }
}
