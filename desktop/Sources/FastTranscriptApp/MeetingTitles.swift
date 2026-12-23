import FastTranscriptClient
import Foundation
import Observation

/// Keep generated names separate from both the recording manifest and calendar data.
enum MeetingTitle {
    static func file(in directory: URL) -> URL { directory.appendingPathComponent("meeting-title.txt") }

    static func read(in directory: URL) -> String? {
        let url = file(in: directory)
        guard SavedMeeting.regularFile(url),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1024,
              let title = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty, title.count <= 100, !title.contains(where: \.isNewline) else { return nil }
        return title
    }
}

@MainActor @Observable
final class MeetingTitles {
    private static let preference = "meetingTitleAgent"
    private let defaults: UserDefaults
    var agent: String {
        didSet { defaults.set(agent, forKey: Self.preference) }
    }
    private(set) var pending: Set<URL> = []
    var failures: [URL: String] = [:]
    private(set) var revision = 0

    init(defaults: UserDefaults) {
        self.defaults = defaults
        agent = defaults.string(forKey: Self.preference) ?? ""
    }

    func generate(document: URL, run: ([String]) async throws -> Data) async -> String? {
        guard !agent.isEmpty, SavedMeeting.regularFile(document),
              pending.insert(document).inserted else { return nil }
        defer { pending.remove(document) }
        failures[document] = nil
        let selected = agent
        do {
            let data = try await run(["notes", document.path, "--title", "--agent", selected,
                                      "--timeout", "90", "--quiet", "--json"])
            let title = try JSONDecoder().decode(NotesResponse.self, from: data).notes
            let url = MeetingTitle.file(in: document.deletingLastPathComponent())
            try Data(title.utf8).write(to: url, options: .atomic)
            revision += 1
            return title
        } catch {
            failures[document] = "\(selected) couldn’t name \(document.deletingLastPathComponent().lastPathComponent).\n\(error.localizedDescription)"
            return nil
        }
    }
}
