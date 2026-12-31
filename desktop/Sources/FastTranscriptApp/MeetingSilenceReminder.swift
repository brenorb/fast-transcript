import AppKit
import FastTranscriptClient
import SwiftUI

/// Runs independently of the main window. Only a new speech timestamp resets
/// the deadline. Speaker attribution edits and silent progress do not count.
@MainActor
final class MeetingSilenceReminder {
    nonisolated static let interval: Duration = .seconds(5 * 60)
    private let interval: Duration
    private var directory: URL?
    private var reply: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var lastSpeechEnd: Double = 0
    private var stop: (() -> Void)?
    private(set) var panel: NSPanel?

    init(interval: Duration = MeetingSilenceReminder.interval) {
        self.interval = interval
    }

    func start(directory: URL? = nil, stop: @escaping () -> Void) {
        cancel()
        self.directory = directory
        self.stop = stop
        schedule()
    }

    func observe(_ update: MeetingEvent.Payload) {
        guard stop != nil else { return }
        let segments = update.reading_changes?.segments.insert ?? update.conversation?.segments ?? update.segments ?? []
        let end = segments.lazy.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map(\.end_s).max() ?? 0
        guard end > lastSpeechEnd else { return }
        lastSpeechEnd = end
        schedule()
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        stop = nil
        lastSpeechEnd = 0
        closePanel()
    }

    private func closePanel() {
        reply?.cancel()
        reply = nil
        if panel != nil, let directory {
            for name in [".quiet-reminder", ".quiet-reply"] {
                let file = directory.appendingPathComponent(name)
                if SavedMeeting.regularFile(file) { try? FileManager.default.removeItem(at: file) }
            }
        }
        panel?.close()
        panel = nil
    }

    private func schedule() {
        timer?.cancel()
        closePanel()
        timer = Task { [weak self, interval] in
            do { try await Task.sleep(for: interval) } catch { return }
            guard !Task.isCancelled else { return }
            self?.show()
        }
    }

    private func show() {
        guard stop != nil, panel == nil else { return }
        let window = NSPanel(contentRect: .zero, styleMask: [.titled, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.title = "Fast Transcript"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let content = NSHostingView(rootView: SilencePrompt { [weak self, weak window] end in
            guard let self, let window, self.panel === window else { return }
            if end {
                let finish = self.stop
                self.cancel()
                finish?()
            } else {
                self.schedule()
            }
        })
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        panel = window
        window.orderFrontRegardless()
        guard let directory else { return }
        let token = Data(UUID().uuidString.utf8)
        let prompt = directory.appendingPathComponent(".quiet-reminder")
        let response = directory.appendingPathComponent(".quiet-reply")
        do { try token.write(to: prompt, options: .atomic) } catch { return }
        reply = Task { [weak self, weak window] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let self, let window, self.panel === window else { return }
                if SavedMeeting.regularFile(response),
                   (try? response.resourceValues(forKeys: [.fileSizeKey]).fileSize) == token.count,
                   (try? Data(contentsOf: response)) == token {
                    self.schedule()
                    return
                }
            }
        }
    }
}

private struct SilencePrompt: View {
    let answer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Is the meeting over?", systemImage: "record.circle.fill")
                .font(.title2.bold()).foregroundStyle(.primary, .red)
            Text("Fast Transcript is still recording. No speech has been recognized for five minutes.")
                .font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            Text("Keep recording to get another reminder after five more quiet minutes.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Keep recording") { answer(false) }
                    .keyboardShortcut(.cancelAction)
                Button("End and save meeting") { answer(true) }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .fixedSize(horizontal: false, vertical: true)
    }
}
