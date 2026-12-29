import FastTranscriptClient
import Foundation
import Observation

/// Owns a presentation session. All capture, recovery, models and files belong
/// to the CLI supervisor; this object survives main-window dismissal.
@MainActor @Observable
final class MeetingController {
    enum State { case off, starting, recording, finishing, replaying, cancelling, completed, cancelled, failed }
    @ObservationIgnored let silenceReminder: MeetingSilenceReminder

    init(reminder: MeetingSilenceReminder? = nil) {
        silenceReminder = reminder ?? MeetingSilenceReminder()
    }

    var state = State.off {
        didSet {
            if state != .recording { silenceReminder.cancel() }
            if !isActive && manifest == nil { dismissCoverage() }
            if state == .failed || state == .cancelled { recognitionWarning = nil }
        }
    }
    private(set) var recordingStartedAt: Date?
    var error: String?
    var status = "Ready"
    var directory: URL?
    var manifest: MeetingManifest? {
        didSet {
            // Completion repeats the saved manifest. Keep dismissals for that same report.
            guard manifest != oldValue else { return }
            reconnecting = [:]
            coverageWarnings = manifest.map(MeetingWarning.saved) ?? []
        }
    }
    private(set) var devices: [String: String] = [:]
    private var reconnecting: [String: MeetingWarning] = [:]
    private(set) var coverageWarnings: [MeetingWarning] = []
    var recognitionWarning: MeetingWarning?

    func dismissCoverage() { coverageWarnings = [] }

    private func updateSource(_ data: MeetingEvent.Payload) {
        guard let track = data.track else { return }
        switch data.state {
        case "ready":
            devices[track] = data.device
        case "reconnecting":
            devices[track] = nil
            guard reconnecting[track] == nil else { return }
            let warning = MeetingWarning.live(track: track, reason: data.reason)
            reconnecting[track] = warning
            coverageWarnings.append(warning)
        case "receiving":
            guard let resolved = reconnecting.removeValue(forKey: track) else { return }
            coverageWarnings.removeAll { $0 == resolved }
        default: return
        }
    }

    private func clearWarnings() {
        devices = [:]
        reconnecting = [:]
        coverageWarnings = []
        recognitionWarning = nil
    }

    @ObservationIgnored var onEvent: ((MeetingEvent) -> Void)?
    @ObservationIgnored var onCompleted: ((MeetingEvent) -> Void)?
    @ObservationIgnored var onFinished: (() -> Void)?
    @ObservationIgnored private var process: CLIProcess?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var savedMode = false
    @ObservationIgnored private var controlStarted = false
    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private var cancelRequested = false
    @ObservationIgnored private var inputError: String?
    @ObservationIgnored var onManualEndRequested: (() -> Void)?
    @ObservationIgnored private var externalSession = false
    @ObservationIgnored private var externalStop: (() -> Void)?
    @ObservationIgnored private var externalCancel: (() -> Void)?
    @ObservationIgnored private var externalCompletion: MeetingEvent?

    var ownsAutomaticSession: Bool { externalSession }
    var isActive: Bool { [.starting, .recording, .finishing, .replaying, .cancelling].contains(state) }
    var canStop: Bool { !savedMode && [.starting, .recording].contains(state) }
    var indicatorTitle: String {
        switch state {
        case .starting: return "Fast Transcript is preparing a meeting"
        case .recording: return "Fast Transcript is recording a meeting"
        case .replaying: return "Fast Transcript is transcribing saved meeting audio"
        default: return "Fast Transcript is finishing a meeting"
        }
    }

    func start(executable: URL, outputDirectory: URL, savedDirectory: URL? = nil,
               environment: [String: String]? = nil, beforeStart: @escaping @MainActor () async -> Void) {
        guard !isActive else { return }
        resetSession(savedDirectory: savedDirectory)
        let token = session
        let process = CLIProcess()
        self.process = process
        task = Task {
            defer {
                if session == token {
                    self.process = nil
                    task = nil
                    onFinished?()
                }
            }
            await beforeStart()
            guard !Task.isCancelled, !cancelRequested else { state = .cancelled; status = "Stopped before recording"; return }
            let arguments: [String]
            if let savedDirectory { arguments = ["meeting", "transcribe", savedDirectory.path, "--json", "--quiet"] }
            else { arguments = ["meeting", "--control", "--json", "--output-dir", outputDirectory.path, "--quiet"] }
            var decoder = MeetingStreamDecoder(mode: savedMode ? .saved : .live)
            var diagnostics = Data()
            var exitStatus: Int32?
            var completedEvent: MeetingEvent?
            do {
                for try await event in process.events(executable: executable, arguments: arguments, environment: environment, controlInput: !savedMode) {
                    switch event {
                    case .stdout(let bytes):
                        for message in try decoder.append(bytes) {
                            if message.type == "ready", !savedMode {
                                if stopRequested || cancelRequested { process.cancel() }
                                else {
                                    controlStarted = true
                                    try await process.writeInput(Data("{\"action\":\"start\"}\n".utf8))
                                }
                            }
                            if message.type == "completed" { completedEvent = message }
                            present(message)
                        }
                    case .stderr(let bytes):
                        diagnostics.append(bytes)
                        if diagnostics.count > 8192 { diagnostics = Data(diagnostics.suffix(8192)) }
                    case .exited(let status): exitStatus = status
                    }
                }
                try decoder.finish(exitStatus: exitStatus ?? 1)
                if decoder.completed, let completedEvent {
                    finishSuccessful(completedEvent)
                } else {
                    state = .cancelled
                    status = directory == nil ? "Stopped before recording" : "Cancelled · saved audio retained"
                }
            } catch {
                process.cancel()
                if cancelRequested || stopRequested && !controlStarted {
                    state = .cancelled
                    status = directory == nil ? "Stopped before recording" : "Cancelled · saved audio retained"
                } else {
                    let detail = String(decoding: diagnostics, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    self.error = inputError ?? decoder.errorMessage ?? (detail.isEmpty ? error.localizedDescription : detail)
                    state = .failed
                    status = directory == nil ? "Meeting could not start" : "Meeting stopped · saved audio retained"
                }
            }
        }
    }

    private func resetSession(savedDirectory: URL?) {
        session = UUID()
        recordingStartedAt = nil
        savedMode = savedDirectory != nil
        state = savedMode ? .replaying : .starting
        status = savedMode ? "Transcribing saved meeting…" : "Preparing meeting…"
        directory = savedDirectory
        manifest = nil
        clearWarnings()
        error = nil
        inputError = nil
        stopRequested = false
        cancelRequested = false
        controlStarted = false
        externalSession = false; externalStop = nil; externalCancel = nil; externalCompletion = nil
    }

    /// The watcher owns transport and validates nested events with the same decoder.
    func beginAutomatic(stop: @escaping () -> Void, cancel: @escaping () -> Void) -> Bool {
        guard !isActive else { return false }
        resetSession(savedDirectory: nil)
        externalSession = true; externalStop = stop; externalCancel = cancel
        return true
    }

    func receiveAutomatic(_ message: MeetingEvent) {
        guard externalSession else { return }
        present(message)
        if message.type == "completed" { externalCompletion = message }
    }

    func finishAutomatic() {
        guard externalSession, let completed = externalCompletion else { return }
        externalSession = false; externalStop = nil; externalCancel = nil; externalCompletion = nil
        finishSuccessful(completed)
        onFinished?()
    }

    func endAutomatic(error message: String? = nil) {
        guard externalSession else { return }
        externalSession = false; externalStop = nil; externalCancel = nil; externalCompletion = nil
        error = message
        state = message == nil ? .cancelled : .failed
        status = message == nil ? "Automatic recording stopped · saved audio retained" : "Automatic recording needs attention · saved audio retained"
        onFinished?()
    }

    private func finishSuccessful(_ completed: MeetingEvent) {
        state = .completed
        status = "Meeting complete · saved locally"
        onCompleted?(completed)
    }

    private func present(_ message: MeetingEvent) {
        switch message.type {
        case "started":
            directory = message.data.directory.map { URL(fileURLWithPath: $0) }
            if !savedMode { status = stopRequested ? "Stopping capture…" : "Opening microphone and system audio…" }
        case "recording":
            recordingStartedAt = Date()
            state = stopRequested ? .finishing : .recording
            status = stopRequested ? "Stopping capture…" : "Recording meeting · microphone and system audio"
            if state == .recording {
                silenceReminder.start(directory: directory) { [weak self] in self?.stop() }
            }
        case "update":
            silenceReminder.observe(message.data)
        case "source_status":
            updateSource(message.data)
        case "recognition_error":
            recognitionWarning = MeetingWarning(title: "Transcription stopped",
                reason: message.data.message ?? "The speech model stopped responding.",
                action: message.data.recording_continues == true
                    ? "Audio is still recording. After you stop, choose Transcribe saved audio to retry."
                    : "Choose Transcribe saved audio to retry.")
        case "speaker_status":
            let detail = message.data.message ?? "The recorder didn’t report a cause."
            let prefix = "Speaker labels unavailable; transcription continues: "
            recognitionWarning = MeetingWarning(title: "Speaker labels unavailable",
                reason: detail.hasPrefix(prefix) ? String(detail.dropFirst(prefix.count)) : detail,
                action: "To retry after the meeting, choose File → Transcribe saved meeting audio…")
        case "saved":
            manifest = message.data.manifest
            state = .finishing
            status = "Audio saved · finishing transcript…"
        case "restored":
            manifest = message.data.manifest
        case "completed":
            manifest = message.data.result?.meeting
        case "cancelled":
            state = .cancelling
        default: break
        }
        onEvent?(message)
    }

    func clearPresentation() {
        guard !isActive else { return }
        state = .off; error = nil; directory = nil; manifest = nil
        clearWarnings()
    }

    func stop() {
        guard canStop else { return }
        stopRequested = true
        if !externalSession { onManualEndRequested?() }
        state = .finishing
        status = "Stopping capture…"
        if externalSession { externalStop?() }
        else if controlStarted { send("stop") }
        else { cancelRequested = true; process?.cancel() }
    }

    func cancel() {
        guard isActive else { return }
        cancelRequested = true
        if !externalSession { onManualEndRequested?() }
        state = .cancelling
        status = "Cancelling · keeping saved audio…"
        // The supervisor bounds termination even if native setup/inference blocks.
        if externalSession { externalCancel?() }
        else { process?.cancel() }
    }

    private func send(_ action: String) {
        guard let process else { return }
        let token = session
        Task {
            do { try await process.writeInput(Data("{\"action\":\"\(action)\"}\n".utf8)) }
            catch {
                guard session == token, isActive, !cancelRequested else { return }
                inputError = error.localizedDescription
                process.cancel()
            }
        }
    }

    func shutdown() async {
        let pending = task
        cancel()
        await pending?.value
    }
}
