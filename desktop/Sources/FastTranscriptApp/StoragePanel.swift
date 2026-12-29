import AppKit
import SwiftUI

@MainActor
struct StoragePanel: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var days = 0
    @State private var items: [LibraryReport.Entry] = []
    @State private var changing = false
    @State private var problem: String?
    @State private var receipt: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Meeting storage").font(.title2.bold())
                Spacer()
                Picker("Show", selection: $days) {
                    Text("All meetings").tag(0)
                    ForEach([30, 90, 365], id: \.self) { age in Text("Older than \(age) days").tag(age) }
                }.fixedSize().disabled(changing)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(changing)
            }
            let bytes = items.reduce(Int64(0)) { $0 + $1.audio_bytes }
            Text("\(items.count) meetings · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) of local audio")
                .foregroundStyle(.secondary)
            Text("Back up copies a meeting. Archive verifies the copy and removes local audio. Your transcript and notes stay here. Choose a private external drive to reclaim space.")
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                NoticeBanner(kind: .error, title: "Check meeting storage", message: problem,
                             guidance: "Check the folder permissions, available space and connection to the backup drive.",
                             dismiss: { self.problem = nil }) {}
            }
            if let receipt { Text(receipt).textSelection(.enabled).lineLimit(3) }
            if changing { ProgressView().controlSize(.small) }
            List(items) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.title).font(.headline).lineLimit(1)
                        Spacer()
                        if item.archive != nil {
                            Button("Restore audio…") { choose(item, "--restore") }
                        } else if item.audio_bytes > 0 {
                            Button("Back up…") { choose(item, "--backup") }
                            Button("Archive…") { choose(item, "--archive") }.disabled(!item.has_text)
                        }
                    }
                    Text(item.date.formatted(date: .abbreviated, time: .shortened) + "  ·  " +
                         ByteCountFormatter.string(fromByteCount: item.audio_bytes, countStyle: .file))
                        .foregroundStyle(.secondary)
                    if let archive = item.archive { Text(archive).textSelection(.enabled).font(.caption) }
                }.padding(.vertical, 4).buttonStyle(.borderless)
            }.listStyle(.plain).disabled(changing || workspace.busy)
        }.padding(22).frame(width: 610, height: 490)
        .interactiveDismissDisabled(changing)
        .task(id: days) { await refresh() }
    }

    private func refresh() async {
        do {
            let flags = days == 0 ? [] : ["--older-than-days", String(days)]
            let data = try await workspace.libraryOutput(["library", "--meetings", "--root", workspace.libraryRoot.path] + flags)
            try Task.checkCancellation()
            let report = try JSONDecoder().decode(LibraryReport.self, from: data)
            items = report.items
            if !report.unreadable.isEmpty { problem = report.unreadable.joined(separator: "\n") }
        } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func choose(_ item: LibraryReport.Entry, _ action: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = action != "--restore"
        panel.message = action == "--restore" ? "Choose this meeting’s backup folder." : "Choose a private destination for a new copy of this meeting, including audio."
        panel.prompt = action == "--archive" ? "Archive and remove local audio" : action == "--restore" ? "Restore audio" : "Back up"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        changing = true
        problem = nil
        receipt = nil
        Task {
            defer { changing = false }
            do {
                let data = try await workspace.libraryOutput(["storage", item.url.deletingLastPathComponent().path, action, destination.path])
                struct Result: Decodable { let action, backup: String }
                let result = try JSONDecoder().decode(Result.self, from: data)
                receipt = "Meeting \(result.action) · \(result.backup)"
            } catch { problem = error.localizedDescription }
            await refresh()
        }
    }
}
