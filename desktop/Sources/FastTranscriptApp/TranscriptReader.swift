import SwiftUI

struct TranscriptScrollMetrics: Equatable {
    var originY: CGFloat
    var contentHeight: CGFloat
    var viewportHeight: CGFloat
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
        let atBottom = metrics.originY + metrics.contentHeight <= metrics.viewportHeight + 12
        let changed = previous == nil || previous?.contentHeight != metrics.contentHeight
            || previous?.viewportHeight != metrics.viewportHeight
        if let previous {
            if atBottom { following = true }
            else if metrics.originY > previous.originY + 0.1 { following = false }
        }
        previous = metrics
        return following && changed && !atBottom
    }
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
                        Color.clear.frame(height: 1).id(bottom)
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
                        // A user scroll can arrive between layout and this turn.
                        guard position.following else { return }
                        proxy.scrollTo(bottom, anchor: .bottom)
                    }
                }
            }
        }
    }
}
