import SwiftUI

struct NoticeBanner<Actions: View>: View {
    enum Kind { case warning, error }
    let kind: Kind
    let title: String
    let message: String
    var guidance: String? = nil
    let dismiss: () -> Void
    @ViewBuilder let actions: () -> Actions
    @State private var showingDetails = false

    private var color: Color { kind == .warning ? .orange : .red }

    var body: some View {
        let first = String(message.prefix(180).prefix { !$0.isNewline })
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: kind == .warning ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                .font(.title3).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                if !title.isEmpty {
                    Text(title).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                }
                Text(first == message ? message : first + "…").textSelection(.enabled)
                if let guidance { Text(guidance) }
                HStack(spacing: 12) {
                    actions()
                    if first != message {
                        Button("Details") { showingDetails = true }
                            .popover(isPresented: $showingDetails) {
                                ScrollView {
                                    Text(message).font(.body).textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                                }
                                .frame(width: 480, height: 240)
                            }
                    }
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.body.bold())
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(kind == .warning ? "Dismiss warning" : "Dismiss error")
            .accessibilityLabel(kind == .warning ? "Dismiss \(title)" : "Dismiss error")
        }
        .padding(12)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.4)) }
    }
}

struct AudioWarnings: View {
    let warnings: [MeetingWarning]
    let dismiss: () -> Void
    let showText: ((Double) -> Void)?
    @State private var index = 0

    var body: some View {
        if !warnings.isEmpty {
            let position = min(index, warnings.count - 1)
            let warning = warnings[position]
            NoticeBanner(kind: .warning, title: warning.title, message: warning.reason,
                         guidance: warning.action, dismiss: dismiss) {
                if let seconds = warning.seconds, let showText {
                    Button("Show nearby text") { showText(seconds) }
                        .accessibilityIdentifier("showNearbyText")
                }
                if warnings.count > 1 {
                    Button { index = position - 1 } label: { Image(systemName: "chevron.left") }
                        .disabled(position == 0).accessibilityLabel("Previous audio issue")
                    Text("\(position + 1) of \(warnings.count)").monospacedDigit()
                    Button { index = position + 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(position == warnings.count - 1).accessibilityLabel("Next audio issue")
                }
            }
            .accessibilityIdentifier("meetingCoverage")
            .onChange(of: warnings) { index = 0 }
        }
    }
}
