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

/// Keep the complete document in one text storage so Find reaches offscreen paragraphs.
struct SearchableDocument: NSViewRepresentable {
    let text: String
    let paragraphs: [TranscriptSegment]
    let find: DocumentFind

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.findBarPosition = .aboveContent
        guard let reader = scroll.documentView as? NSTextView else { return scroll }
        reader.isEditable = false
        reader.isSelectable = true
        reader.drawsBackground = false
        reader.usesFindBar = true
        reader.isIncrementalSearchingEnabled = true
        reader.textContainer?.lineFragmentPadding = 0
        reader.setAccessibilityIdentifier(paragraphs.isEmpty ? "transcriptText" : "meetingTranscript")
        find.reader = reader
        return scroll
    }

    final class Coordinator {
        var text: String?
        var paragraphs: [TranscriptSegment] = []
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let previous = context.coordinator
        guard previous.text != text || previous.paragraphs != paragraphs,
              let reader = scroll.documentView as? NSTextView else { return }
        previous.text = text
        previous.paragraphs = paragraphs
        reader.textStorage?.setAttributedString(render())
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else { return nil }
        let margin = paragraphs.isEmpty ? 24 : max(24, (width - 760) / 2)
        (scroll.documentView as? NSTextView)?.textContainerInset = NSSize(width: margin, height: 24)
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
