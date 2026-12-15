import SwiftUI

struct TranscriptScrollMetrics: Equatable {
    var originY: CGFloat
    var contentHeight: CGFloat
    var viewportHeight: CGFloat
    var viewportWidth: CGFloat = 0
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

struct TranscriptReader<Content: View>: View {
    private let content: Content
    private let reserveSpace: Bool
    @State private var retainedHeight: CGFloat = 0
    @State private var measuredWidth: CGFloat = 0
    @State private var position: TranscriptScrollState
    @State private var coordinateSpace = UUID()
    private let bottom = "transcript-bottom"

    init(initiallyFollowing: Bool, reserveSpace: Bool = false, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.reserveSpace = reserveSpace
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
                    // A shorter draft must not force NSClipView to clamp the
                    // offset upward. New text fills the blank space first.
                    .frame(minHeight: reserveSpace && measuredWidth == viewport.size.width
                           ? retainedHeight : 0, alignment: .top)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: TranscriptScrollPreference.self,
                                value: TranscriptScrollMetrics(
                                    originY: geometry.frame(in: .named(coordinateSpace)).minY,
                                    contentHeight: geometry.size.height,
                                    viewportHeight: viewport.size.height,
                                    viewportWidth: viewport.size.width))
                        }
                    }
                }
                .coordinateSpace(name: coordinateSpace)
                .accessibilityIdentifier("transcriptReader")
                .accessibilityValue(position.following ? "Following transcript" : "Reading earlier text")
                .help("New text follows automatically. Scroll up to read earlier text; return to the bottom to follow again.")
                .onPreferenceChange(TranscriptScrollPreference.self) { metrics in
                    guard let metrics else { return }
                    if reserveSpace && (measuredWidth != metrics.viewportWidth || metrics.contentHeight > retainedHeight) {
                        measuredWidth = metrics.viewportWidth
                        retainedHeight = metrics.contentHeight
                    }
                    guard position.observe(metrics) else { return }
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
