import FastTranscriptClient
import SwiftUI

struct SavedMeeting: Identifiable, Sendable {
    let id: URL
    let title: String
    let date: Date
    let hasTranscript: Bool
    let audioNotice: String?
    private let state: String?

    // The CLI can finish a transcript while the history list is visible.
    var shouldOpen: Bool {
        hasTranscript || Self.regularFile(id.appendingPathComponent("transcript.json"))
    }

    private struct Metadata: Decodable {
        let started_at_unix_ms: UInt64
        let state: String?
        let route_interruptions: [MeetingManifest.RouteInterruption]?
        var audioNotice: String? {
            if state == "interrupted" { return "Recording interrupted" }
            let count = route_interruptions?.count ?? 0
            guard count > 0 else { return nil }
            return count == 1 ? "1 audio interruption" : "\(count) audio interruptions"
        }
        let calendar_event: MeetingManifest.CalendarEvent?
    }

    static func load(from root: URL) throws -> [SavedMeeting] {
        let directories: [URL]
        do {
            directories = try FileManager.default.contentsOfDirectory(at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)
        } catch CocoaError.fileReadNoSuchFile { return [] }

        var items: [SavedMeeting] = []
        for directory in directories {
            try Task.checkCancellation()
            let file = directory.appendingPathComponent("meeting.json")
            guard let info = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  info.isDirectory == true, info.isSymbolicLink == false,
                  regularFile(file),
                  let data = try? Data(contentsOf: file),
                  let metadata = try? JSONDecoder().decode(Metadata.self, from: data) else { continue }
            let title = metadata.calendar_event?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            items.append(SavedMeeting(id: directory, title: title.isEmpty ? "Meeting" : title,
                date: Date(timeIntervalSince1970: Double(metadata.started_at_unix_ms) / 1000),
                hasTranscript: regularFile(directory.appendingPathComponent("transcript.json")),
                audioNotice: metadata.audioNotice, state: metadata.state))
        }
        return items.sorted { $0.date > $1.date }
    }

    static func latestWithSpeech(in root: URL) throws -> URL? {
        for item in try load(from: root) where item.hasTranscript && item.state == "stopped" {
            try Task.checkCancellation()
            let file = item.id.appendingPathComponent("transcript.json")
            guard let data = try? Data(contentsOf: file),
                  let snapshot = try? JSONDecoder().decode(TranscriptSnapshot.self, from: data),
                  snapshot.meeting?.state != "interrupted",
                  !snapshot.readingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            return item.id
        }
        return nil
    }

    static func hasSavedAudio(in directory: URL) -> Bool {
        regularFile(directory.appendingPathComponent("meeting.json")) &&
            ["microphone.pcm", "system.pcm"].contains { name in
                let track = directory.appendingPathComponent(name)
                return regularFile(track) && ((try? track.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
            }
    }

    static func regularFile(_ url: URL) -> Bool {
        let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return info?.isRegularFile == true && info?.isSymbolicLink == false
    }
}

struct MeetingHistory: View {
    let workspace: Workspace
    @State private var items: [SavedMeeting]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Meeting history").font(.largeTitle.bold())
            if failed {
                ContentUnavailableView("Couldn’t read saved meetings", systemImage: "folder.badge.questionmark")
            } else if let items {
                if items.isEmpty {
                    ContentUnavailableView("No meetings yet", systemImage: "clock",
                        description: Text("Meetings recorded on this Mac will appear here."))
                } else {
                    List(items) { item in
                        Button {
                            if item.shouldOpen { workspace.openMeeting(item.id) }
                            else { workspace.startMeeting(savedDirectory: item.id) }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: item.hasTranscript ? "doc.text" : "waveform")
                                    .foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.headline).lineLimit(1)
                                    Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                        .foregroundStyle(.secondary)
                                    if let notice = item.audioNotice {
                                        Label {
                                            Text(notice).foregroundStyle(.primary)
                                        } icon: {
                                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                        }
                                        .font(.body)
                                    }
                                }
                                Spacer()
                                Text(item.hasTranscript ? "Open" : "Transcribe audio").foregroundStyle(.tint)
                            }
                            .padding(.vertical, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(!workspace.canStartMeeting)
                    }
                    .listStyle(.plain)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            let directory = workspace.meetingsDirectory
            let scan = Task.detached(priority: .userInitiated) { try SavedMeeting.load(from: directory) }
            do {
                items = try await withTaskCancellationHandler { try await scan.value } onCancel: { scan.cancel() }
            } catch is CancellationError {
            } catch { failed = true }
        }
    }
}
