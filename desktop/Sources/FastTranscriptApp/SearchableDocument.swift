import AppKit
import FastTranscriptClient
import SwiftUI

/// Route Edit commands to the visible reader, even before the user clicks its text.
@MainActor
final class DocumentFind: ObservableObject {
    @Published var available = false
    weak var reader: NSTextView?
    var pendingTime: Double?

    // Capture UTF-16 ranges while rendering so repeated phrases and speaker labels
    // cannot send a time-based jump to another occurrence of the same words.
    fileprivate var locations: [(start: Double, end: Double, range: NSRange)] = []

    var selectedTime: Double {
        guard let reader else { return 0 }
        let offset = reader.selectedRange().location
        return locations.first { NSMaxRange($0.range) >= offset }?.start ?? locations.last?.start ?? 0
    }

    func passage(at seconds: Double) -> Double? {
        locations.first { $0.start <= seconds && seconds < $0.end }?.start
    }

    func showNearbyText(_ seconds: Double) {
        guard available, let reader, let nearest = locations.first(where: { $0.start <= seconds && seconds < $0.end }) ?? locations.min(by: {
            max($0.start - seconds, seconds - $0.end, 0) < max($1.start - seconds, seconds - $1.end, 0)
        }) else { return }
        reader.window?.makeFirstResponder(reader)
        reader.setSelectedRange(nearest.range)
        reader.scrollRangeToVisible(nearest.range)
    }

    func perform(_ action: NSTextFinder.Action) {
        guard available, let reader, let window = reader.window, window.isKeyWindow, window.attachedSheet == nil else { return }
        if action == .showFindInterface { window.makeFirstResponder(reader) }
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        reader.performTextFinderAction(sender)
    }
}

struct DocumentFindCommands: Commands {
    let find: DocumentFind

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            FindMenuItems(find: find)
        }
    }
}

private struct FindMenuItems: View {
    @ObservedObject var find: DocumentFind

    var body: some View {
        Group {
            Button("Find…") { find.perform(.showFindInterface) }
                .keyboardShortcut("f")
            Button("Find Next") { find.perform(.nextMatch) }
                .keyboardShortcut("g")
            Button("Find Previous") { find.perform(.previousMatch) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
        }
        .disabled(!find.available)
    }
}

final class DocumentScrollView: NSScrollView {
    var hasSpeakers = false

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let reader = documentView as? NSTextView, let container = reader.textContainer,
              contentSize.width > 48 else { return }
        if reader.minSize.height != contentSize.height {
            reader.minSize = NSSize(width: 0, height: contentSize.height)
        }
        let margin = hasSpeakers ? max(24, (contentSize.width - 760) / 2) : 24
        let inset = NSSize(width: margin, height: 24)
        if reader.textContainerInset != inset { reader.textContainerInset = inset }
        // Let AppKit rewrap visible lines during a drag. Settle the full scroll
        // range once the window stops moving, before reading resumes.
        if !inLiveResize { reader.layoutManager?.ensureLayout(for: container) }
    }
}

/// Keep the complete document in one text storage so Find reaches offscreen paragraphs.
struct SearchableDocument: NSViewRepresentable {
    let text: String
    let paragraphs: [TranscriptSegment]
    let find: DocumentFind

    func makeNSView(context: Context) -> DocumentScrollView {
        let scroll = DocumentScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.findBarPosition = .aboveContent
        // During resize, let TextKit lay out the visible paragraphs independently.
        let reader = NSTextView(usingTextLayoutManager: false)
        reader.layoutManager?.allowsNonContiguousLayout = true
        reader.isVerticallyResizable = true
        reader.isHorizontallyResizable = false
        reader.autoresizingMask = [.width]
        reader.textContainer?.widthTracksTextView = true
        reader.textContainer?.heightTracksTextView = false
        reader.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = reader
        reader.isEditable = false
        reader.isSelectable = true
        reader.drawsBackground = false
        reader.usesFindBar = true
        reader.isIncrementalSearchingEnabled = true
        reader.textContainer?.lineFragmentPadding = 0
        find.reader = reader
        return scroll
    }

    final class Coordinator {
        var text: String?
        var paragraphs: [TranscriptSegment] = []
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateNSView(_ scroll: DocumentScrollView, context: Context) {
        let previous = context.coordinator
        guard previous.text != text || previous.paragraphs != paragraphs,
              let reader = scroll.documentView as? NSTextView else { return }
        previous.text = text
        previous.paragraphs = paragraphs
        scroll.hasSpeakers = !paragraphs.isEmpty
        scroll.needsLayout = true
        reader.setAccessibilityIdentifier(paragraphs.isEmpty ? "transcriptText" : "meetingTranscript")
        reader.textStorage?.setAttributedString(render())
        if let time = find.pendingTime {
            find.pendingTime = nil
            DispatchQueue.main.async { [weak reader] in
                guard find.reader === reader else { return }
                find.showNearbyText(time)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: DocumentScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else { return nil }
        return CGSize(width: width, height: height)
    }

    func render() -> NSAttributedString {
        let body = NSMutableParagraphStyle()
        body.lineSpacing = paragraphs.isEmpty ? 5 : 6
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: paragraphs.isEmpty ? 16 : 17),
            .foregroundColor: NSColor.textColor, .paragraphStyle: body
        ]
        find.locations.removeAll(keepingCapacity: true)
        guard !paragraphs.isEmpty else { return NSAttributedString(string: text, attributes: attributes) }
        body.paragraphSpacing = 18
        let label = NSMutableParagraphStyle()
        label.paragraphSpacing = 5
        let result = NSMutableAttributedString()
        for (index, paragraph) in paragraphs.enumerated() {
            if let speaker = paragraph.speaker {
                result.append(NSAttributedString(string: speaker + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: label
                ]))
            }
            find.locations.append((paragraph.start_s, paragraph.end_s,
                                   NSRange(location: result.length, length: paragraph.text.utf16.count)))
            result.append(NSAttributedString(string: paragraph.text + (index == paragraphs.count - 1 ? "" : "\n"),
                                             attributes: attributes))
        }
        return result
    }
}
