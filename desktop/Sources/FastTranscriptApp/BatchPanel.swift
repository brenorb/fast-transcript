import AppKit
import FastTranscriptClient
import SwiftUI

struct BatchReport: Decodable {
    struct Job: Decodable, Identifiable {
        let id, path: String
        let error: String?
        let completed: Bool
        var name: String { URL(fileURLWithPath: path).lastPathComponent }
    }
    let active: String?
    let paused: Bool
    let items: [Job]
    var waiting: Int { items.filter { !$0.completed && $0.error == nil }.count }
}

@MainActor
struct BatchPanel: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var report: BatchReport?
    @State private var problem: String?
    @State private var running = false
    @State private var changing = false
    @State private var dismissed: Set<String> = []

    private var active: Bool { running || report?.active != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("File queue").font(.title2.bold())
                Spacer()
                Button("Add files or folders…") { choose() }.disabled(changing)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(running || changing)
            }
            if let problem {
                NoticeBanner(kind: .error, title: "Couldn’t update queue", message: problem,
                             guidance: "Check the files and available storage.", dismiss: { self.problem = nil }) {}
            }
            if let report {
                let count = report.items.filter(\.completed).count
                let failures = report.items.filter { $0.error != nil }.count
                Text("\(count) of \(report.items.count) saved · \(failures) need attention")
                    .foregroundStyle(.secondary)
                if report.items.isEmpty {
                    ContentUnavailableView("Add audio or video", systemImage: "list.bullet",
                                           description: Text("Folders include media in subfolders. Each file gets its own library entry."))
                } else {
                    List(report.items) { job in
                        HStack {
                            if report.active == job.id { ProgressView().controlSize(.small) }
                            else { Image(systemName: job.completed ? "checkmark.circle" : job.error == nil ? "clock" : "exclamationmark.triangle") }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(job.name).lineLimit(1).truncationMode(.middle).help(job.path)
                                if let reason = job.error {
                                    if !dismissed.contains(job.id) {
                                        NoticeBanner(kind: .error, title: "File skipped", message: reason,
                                                     guidance: "Check the file, choose Retry and start the queue.",
                                                     dismiss: { dismissed.insert(job.id) }) {}
                                    }
                                } else {
                                    Text(job.completed ? "Saved in Library" : report.active == job.id ? "Transcribing…" : "Waiting")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if report.active != job.id {
                                if job.completed {
                                    Button("Open") { open(job) }.disabled(active)
                                } else if job.error != nil {
                                    Button("Retry") { update(["retry", job.id]) }
                                } else {
                                    Button("Move up next") { update(["first", job.id]) }
                                }
                                Button("Remove", systemImage: "minus.circle") { update(["remove", job.id]) }
                                    .labelStyle(.iconOnly).help("Remove from this list. Keep the file and any saved transcript.")
                            }
                        }.padding(.vertical, 6).buttonStyle(.borderless).disabled(changing)
                    }.listStyle(.plain)
                }
                HStack {
                    Text("Uses full files and your speech model.").foregroundStyle(.secondary)
                    Spacer()
                    if active {
                        Button(report.paused ? "Pausing…" : "Pause after this file") { update(["pause"]) }
                            .disabled(changing || report.paused)
                    } else {
                        Button(report.paused ? "Resume" : "Start queue") { run() }
                            .buttonStyle(.borderedProminent).disabled(changing || workspace.busy || report.waiting == 0)
                    }
                }
            } else { Spacer() }
        }.padding(22).frame(width: 620, height: 460)
        .interactiveDismissDisabled(running || changing)
        .task {
            let paths = workspace.pendingBatch
            workspace.pendingBatch = []
            changing = true
            await load(paths.isEmpty ? [] : ["add", "--"] + paths)
            changing = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                if active && !changing { await load([]) }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio, .movie, .data]
        if panel.runModal() == .OK { update(["add", "--"] + panel.urls.map(\.path)) }
    }

    private func open(_ job: BatchReport.Job) {
        let url = workspace.libraryRoot.appendingPathComponent(job.id)
        let reviewed = url.appendingPathComponent("reviewed.json")
        dismiss()
        workspace.openDocument(SavedMeeting.regularFile(reviewed) ? reviewed : url.appendingPathComponent("transcript.json"),
                               title: job.name, isMeeting: false)
    }

    private func update(_ command: [String]) {
        changing = true
        if command.first == "retry", let id = command.last { dismissed.remove(id) }
        Task {
            await load(command)
            changing = false
        }
    }

    private func run() {
        running = true
        Task {
            await load(["run"])
            running = false
        }
    }

    private func load(_ command: [String]) async {
        do {
            let data = try await workspace.batch(command)
            report = try JSONDecoder().decode(BatchReport.self, from: data)
            if !command.isEmpty { problem = nil }
        } catch {
            problem = error.localizedDescription
            if !command.isEmpty { await load([]) }
        }
    }
}
