import FastTranscriptClient
import SwiftUI

struct LibraryReport: Decodable {
    struct Entry: Decodable, Identifiable {
        let title, path, preview: String
        let bytes, audio_bytes, modified: Int64
        let meeting, notes, has_text: Bool
        let archive: String?
        let seconds: Double?
        var id: String { path }
        var url: URL { URL(fileURLWithPath: path) }
        var date: Date { Date(timeIntervalSince1970: Double(modified) / 1000) }
    }
    let items: [Entry]
    let unreadable: [String]
}

@MainActor
struct LibraryPanel: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var report: LibraryReport?
    @State private var problem: String?
    @State private var asking = false
    @State private var storage = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Library").font(.title.bold())
                Spacer()
                Button("Storage…") { storage = true }
                Button("Ask meetings…") { asking = true }
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Preview the passages that match your question on this Mac")
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField("Search meetings, files, speakers and notes", text: $query)
                .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
                .accessibilityIdentifier("librarySearch")
            if let problem {
                NoticeBanner(kind: .warning, title: "Some documents could not be read", message: problem,
                             guidance: "Check the files and folder permissions.", dismiss: { self.problem = nil }) {}
            }
            if let report {
                let total = report.items.reduce(Int64(0)) { $0 + $1.bytes }
                Text("\(report.items.count) results · \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file)) on this Mac")
                    .foregroundStyle(.secondary)
                if report.items.isEmpty {
                    ContentUnavailableView("No matching documents", systemImage: "magnifyingglass")
                } else {
                    List(report.items) { item in
                        Button { open(item) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.notes ? "note.text" : item.meeting ? "person.2" : "doc.text")
                                    .foregroundStyle(.tint).frame(width: 22)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.headline).lineLimit(1)
                                    Text(item.preview.isEmpty ? "Saved recording" : item.preview).lineLimit(2)
                                    Text(item.date.formatted(date: .abbreviated, time: .shortened)
                                         + "  ·  " + ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let seconds = item.seconds, !query.isEmpty {
                                    Text(timeLabel(seconds)).monospacedDigit().foregroundStyle(.tint)
                                }
                            }.padding(.vertical, 6).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(workspace.busy)
                    }.listStyle(.plain)
                }
            } else if problem == nil { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            Spacer(minLength: 0)
        }
        .padding(22).frame(width: 630, height: 465)
        .sheet(isPresented: $storage) { StoragePanel(workspace: workspace) }
        .sheet(isPresented: $asking) {
            MeetingMemory(workspace: workspace, question: query, closeLibrary: { dismiss() })
        }
        .onAppear { focused = true }
        .task(id: storage ? nil : query) {
            if storage { return }
            report = nil
            problem = nil
            do {
                if !query.isEmpty { try await Task.sleep(for: .milliseconds(250)) }
                let data = try await workspace.libraryOutput(["library", "--root", workspace.libraryRoot.path, "--", query])
                try Task.checkCancellation()
                let result = try JSONDecoder().decode(LibraryReport.self, from: data)
                report = result
                if !result.unreadable.isEmpty { problem = result.unreadable.joined(separator: "\n") }
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }

    private func open(_ item: LibraryReport.Entry) {
        dismiss()
        workspace.openDocument(item.url, title: item.title, isMeeting: item.meeting,
                               seconds: query.isEmpty ? nil : item.seconds, showNotes: item.notes)
    }
}

func timeLabel(_ seconds: Double) -> String {
    let value = Int(exactly: seconds.rounded(.down)) ?? 0
    return String(format: "%02d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
}

struct ReviewContent: Decodable {
    let revision: String
    let segments: [TranscriptSegment]
    let suggested_splits: [Int]
}

@MainActor
struct ReviewPanel: View {
    let workspace: Workspace
    let document: URL
    @Environment(\.dismiss) private var dismiss
    @State private var content: ReviewContent?
    @State private var index = 0
    @State private var text = ""
    @State private var speaker = ""
    @State private var renameAll = false
    @State private var paragraph = false
    @State private var pendingSelection: Int?
    @State private var discard = false
    private var dirty: Bool {
        guard let content, content.segments.indices.contains(index) else { return false }
        return changed(content.segments[index])
    }
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Review transcript").font(.title2.bold())
                Spacer()
                Button("Close") { navigate(nil) }.keyboardShortcut(.cancelAction).disabled(working)
            }
            if let problem {
                NoticeBanner(kind: .error, title: "Review unavailable", message: problem,
                             guidance: "Check the transcript and folder permissions.", dismiss: { self.problem = nil }) {}
            }
            if let content, !content.segments.isEmpty {
                let cue = content.segments[index]
                HStack(alignment: .top, spacing: 16) {
                    List(content.segments.indices, id: \.self) { i in
                        Button { navigate(i) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(timeLabel(content.segments[i].start_s)).monospacedDigit()
                                    if content.suggested_splits.contains(i + 1) {
                                        Label("Long gap", systemImage: "scissors").font(.caption)
                                    }
                                }.foregroundStyle(.secondary)
                                Text(content.segments[i].text).lineLimit(2)
                            }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
                                .background(i == index ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain)
                    }.listStyle(.plain).frame(width: 232)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Passage \(index + 1) of \(content.segments.count) · \(timeLabel(cue.start_s))").font(.headline)
                        TextField("Speaker", text: $speaker).textFieldStyle(.roundedBorder)
                        if let previous = cue.speaker {
                            Toggle("Rename all occurrences of \(previous)", isOn: $renameAll)
                                .disabled(previous == speaker)
                        }
                        TextEditor(text: $text).font(.body).padding(6)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                        Toggle("Start a paragraph here", isOn: $paragraph).disabled(index == 0)
                        Text("Changes update a separate copy. The original transcript and recording stay intact.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Split before here") { save(split: true) }.disabled(index == 0 || changed(cue))
                                .help("Save two transcript copies in the library. The audio stays in the original meeting.")
                            Spacer()
                            Button("Save edit") { save(split: false) }.buttonStyle(.borderedProminent)
                                .disabled(!changed(cue) || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }.disabled(working || workspace.busy)
            } else if content != nil {
                ContentUnavailableView("No timed speech to edit", systemImage: "text.alignleft")
            } else if problem == nil { ProgressView() }
            Spacer(minLength: 0)
        }.padding(20).frame(width: 672, height: 466)
        .interactiveDismissDisabled(working || dirty)
        .confirmationDialog("Discard unsaved edits?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { proceed() }
            Button("Keep editing", role: .cancel) {}
        }
        .task {
            do {
                let data = try await workspace.libraryOutput(["review", document.path])
                let result = try JSONDecoder().decode(ReviewContent.self, from: data)
                content = result
                if !result.segments.isEmpty { select(0, in: result) }
            } catch { problem = error.localizedDescription }
        }
    }

    private func navigate(_ target: Int?) {
        guard target != index else { return }
        pendingSelection = target
        if dirty { discard = true } else { proceed() }
    }

    private func proceed() {
        if let content, let pendingSelection { select(pendingSelection, in: content) }
        else { dismiss() }
    }

    private func changed(_ cue: TranscriptSegment) -> Bool {
        text != cue.text || speaker != (cue.speaker ?? "") || paragraph
    }

    private func select(_ number: Int, in content: ReviewContent) {
        index = number
        let cue = content.segments[number]
        text = cue.text
        speaker = cue.speaker ?? ""
        renameAll = false
        paragraph = false
    }

    private func save(split: Bool) {
        guard let content, workspace.completedURL == document else { return }
        let cue = content.segments[index]
        working = true
        Task {
            defer { working = false }
            do {
                var args = ["review", document.path, "--cue", String(index + 1), "--expect", content.revision]
                let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: scratch) }
                if split { args.append("--split") }
                else {
                    if text != cue.text {
                        try text.write(to: scratch, atomically: true, encoding: .utf8)
                        args += ["--text-file", scratch.path]
                    }
                    if speaker != (cue.speaker ?? "") {
                        args += ["--speaker", speaker]
                        if renameAll { args.append("--all") }
                    }
                    if paragraph { args.append("--paragraph") }
                }
                let data = try await workspace.libraryOutput(args)
                struct Result: Decodable { let documents: [String] }
                let result = try JSONDecoder().decode(Result.self, from: data)
                guard workspace.completedURL == document else { dismiss(); return }
                dismiss()
                if split { workspace.status = "Two transcript parts saved · open Library with ⌘K" }
                else if let path = result.documents.first {
                    workspace.openDocument(URL(fileURLWithPath: path), title: workspace.sourceTitle,
                                           isMeeting: workspace.meeting.directory != nil, seconds: cue.start_s)
                }
            } catch { problem = error.localizedDescription }
        }
    }
}
