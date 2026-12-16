import AppKit
import FastTranscriptClient
import SwiftUI

/// Route Edit commands to the visible reader, even before the user clicks its text.
@MainActor
final class DocumentFind: ObservableObject {
    @Published var available = false
    weak var reader: NSTextView?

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
    private var measuredWidth: CGFloat?
    private var textHeight: CGFloat = 0
    private var hasSpeakers = false

    func replaceText(_ text: NSAttributedString, meeting: Bool) {
        guard let reader = documentView as? NSTextView else { return }
        hasSpeakers = meeting
        reader.setAccessibilityIdentifier(meeting ? "meetingTranscript" : "transcriptText")
        reader.textStorage?.setAttributedString(text)
        measuredWidth = nil
        needsLayout = true
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let reader = documentView as? NSTextView, let container = reader.textContainer,
              let manager = reader.layoutManager, contentSize.width > 48 else { return }
        // Keep the current line breaks while dragging the window edge.
        if inLiveResize && measuredWidth != nil { return }
        if reader.frame.width != contentSize.width {
            reader.setFrameSize(NSSize(width: contentSize.width, height: reader.frame.height))
        }
        let inset = NSSize(width: hasSpeakers ? max(24, (contentSize.width - 760) / 2) : 24, height: 24)
        if reader.textContainerInset != inset { reader.textContainerInset = inset }
        if measuredWidth != container.containerSize.width {
            measuredWidth = container.containerSize.width
            manager.ensureLayout(for: container)
            textHeight = ceil(manager.usedRect(for: container).maxY + 2 * inset.height)
        }
        let height = max(contentSize.height, textHeight)
        if reader.frame.height != height {
            reader.setFrameSize(NSSize(width: reader.frame.width, height: height))
        }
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
        // Saved text is immutable while reading. Lay out all lines together so
        // visiting an unseen paragraph never revises the scrollbar's range.
        let reader = NSTextView(usingTextLayoutManager: false)
        reader.layoutManager?.allowsNonContiguousLayout = false
        reader.isVerticallyResizable = false
        reader.isHorizontallyResizable = false
        reader.autoresizingMask = []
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
        guard previous.text != text || previous.paragraphs != paragraphs else { return }
        previous.text = text
        previous.paragraphs = paragraphs
        scroll.replaceText(render(), meeting: !paragraphs.isEmpty)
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
            result.append(NSAttributedString(string: paragraph.text + (index == paragraphs.count - 1 ? "" : "\n"),
                                             attributes: attributes))
        }
        return result
    }
}
