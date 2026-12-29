import AppKit
import CryptoKit
import FastTranscriptClient
import Foundation
import Observation
import UniformTypeIdentifiers

struct ModelCatalog: Decodable {
    let version: Int
    let saved_default: String?
    let environment_override: String?
    let effective_model: String
    let models: [Model]
    struct Model: Decodable, Identifiable {
        let name: String
        let advice: String
        var id: String { name }
    }
}

struct AgentCatalog: Decodable {
    let version: Int
    let default_agent: String?
    let agents: [Agent]
    struct Agent: Decodable, Identifiable {
        let name: String
        let available: Bool
        var id: String { name }
    }
}

struct NotesResponse: Decodable { let notes: String }

struct AutomaticMeetingPreference: Decodable { let version: Int; let enabled: Bool }

struct CalendarStatus: Decodable {
    let version: Int
    let supported: Bool
    let authorization: String
    let name_meetings: Bool
    let queried: Bool
    let calendars: [Calendar]

    struct Calendar: Decodable, Identifiable, Equatable {
        let id: String
        let title: String
        let source: String
    }
}

struct CLIInstallation {
    let executable: URL

    static func locate() throws -> Self {
        let helpers = ProcessInfo.processInfo.environment["FSCRIPT_APP_HELPERS"].map { URL(fileURLWithPath: $0) }
            ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
        let installation = Self(executable: helpers.appendingPathComponent("fscript"))
        guard [installation.executable].allSatisfy({ FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw ClientError("Fast Transcript's command helper is missing. Reinstall the app or rebuild it with scripts/build_macos_app.sh.")
        }
        return installation
    }
}

enum RangeMode: String, CaseIterable, Identifiable {
    case all = "Whole recording", last = "Last part", interval = "Start and end"
    var id: String { rawValue }
}

enum DocumentPane: String, CaseIterable, Identifiable {
    case transcript = "Transcript", notes = "Notes"
    var id: String { rawValue }
}

enum ExportFormat: String, CaseIterable, Identifiable {
    case text, plain, srt, vtt, json
    var id: String { rawValue }
    var title: String {
        switch self {
        case .text: return "Text with timestamps"
        case .plain: return "Plain text"
        case .srt: return "SRT subtitles"
        case .vtt: return "WebVTT subtitles"
        case .json: return "JSON transcript"
        }
    }
    var fileExtension: String { [.text, .plain].contains(self) ? "txt" : rawValue }
}

@MainActor @Observable
final class Workspace {
    var section = HomeSection.meetings
    var showingLibrary = false
    var checkingUpdates = false
    func checkUpdates() {
        guard !checkingUpdates else { return }
        checkingUpdates = true
        Task {
            defer { checkingUpdates = false }
            let alert = NSAlert()
            var release: URL?
            do {
                struct Report: Decodable {
                    let installed: String
                    let latest, release_page, artifact: String?
                    let newer: Bool
                }
                let data = try await libraryOutput(["updates"])
                let report = try JSONDecoder().decode(Report.self, from: data)
                if report.newer, let tag = report.latest, let page = report.release_page, let name = report.artifact {
                    release = URL(string: page)
                    alert.messageText = "Fast Transcript \(tag) is available"
                    alert.informativeText = "You have \(report.installed). Download \(name) from the release page. Quit the app before replacing it in Applications."
                    alert.addButton(withTitle: "Open release page")
                    alert.addButton(withTitle: "Later")
                } else {
                    alert.messageText = "Fast Transcript \(report.installed)"
                    alert.informativeText = report.latest == nil ? "No desktop package for this Mac was found in recent releases." : "No newer desktop release was found for this Mac."
                }
            } catch {
                alert.messageText = "Couldn’t check for updates"
                alert.informativeText = error.localizedDescription
            }
            guard !shuttingDown else { return }
            if alert.runModal() == .alertFirstButtonReturn, let release { NSWorkspace.shared.open(release) }
        }
    }
    var showingBatch = false
    var pendingBatch: [String] = []
    var processingBatch = false
    func batch(_ command: [String]) async throws -> Data {
        let args = ["batch", "--root", libraryRoot.path] + command
        guard command.first == "run" else { return try await libraryOutput(args) }
        guard !busy else { throw ClientError("Finish the current job before starting the queue.") }
        processingBatch = true
        defer { processingBatch = false }
        await dictation.shutdown()
        return try await libraryOutput(args)
    }
    func importSources(_ paths: [String]) {
        guard !busy, let first = paths.first else { return }
        if paths.count == 1 && !URL(fileURLWithPath: first).hasDirectoryPath {
            start(first)
        } else if paths.allSatisfy({ $0.hasPrefix("/") }) {
            pendingBatch = paths
            showingBatch = true
        } else { error = "Choose local files for a batch or open a single link." }
    }
    var noteTemplate = "meeting"
    var libraryRoot: URL { dataDirectory() }
    func showLibrary() { if !busy { showingLibrary = true } }
    func meetingAudio(_ directory: URL, start: Double, track: String) async throws -> Data {
        try await control(["play", directory.path, "--track", track, "--at",
                           String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), start),
                           "--duration", "60", "--wav"])
    }

    func libraryOutput(_ arguments: [String]) async throws -> Data {
        try await control(["--json"] + arguments)
    }

    var hasDocument: Bool { completedURL != nil || !transcript.isEmpty || meeting.directory != nil }
    var showingHome = false
    var atHome: Bool {
        !meeting.isActive && operation == nil && (showingHome || !hasDocument)
    }

    let titles: MeetingTitles
    var historyMessage: String?
    var calendar: CalendarStatus?
    enum Setting: String, CaseIterable {
        case agents = "Agents", calendar = "Calendar", automatic = "Automatic recording"
    }
    private(set) var refreshFailures: [Setting: String] = [:]
    private(set) var refreshing: Set<Setting> = []
    var settingsIssueDismissed = false

    @ObservationIgnored private var controlJobs: [UUID: (process: CLIProcess, task: Task<Data, Error>)] = [:]
    @ObservationIgnored private let controlEnvironment: [String: String]?
    let dictation = DictationController()
    let meeting = MeetingController()
    let automatic = AutomaticMeetingController()
    var automaticMeetingsEnabled = false
    var meetingIndicatorVisible = true
    @ObservationIgnored private var shuttingDown = false
    private var shortcut: DictationShortcut?
    private(set) var shortcutAttempted = false
    var shortcutLabel: String? { shortcut?.label }
    let find = DocumentFind()
    let paste: DictationPaste
    private static var preferences: UserDefaults {
        ProcessInfo.processInfo.environment["FSCRIPT_APP_PREFERENCES_SUITE"].flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }
    var input = ""
    var rangeMode = RangeMode.all
    var rangeStart = ""
    var rangeEnd = ""
    var rangeSummary: String? {
        switch rangeMode {
        case .all: return nil
        case .last: return "Last \(rangeLast)"
        case .interval: return "\(rangeStart.isEmpty ? "Beginning" : rangeStart) to \(rangeEnd.isEmpty ? "end" : rangeEnd)"
        }
    }
    var rangeLast = "5:00"
    var pane = DocumentPane.transcript
    var transcript = ""
    private(set) var meetingDraft = LiveMeetingDraft()
    private struct MeetingLayout {
        var text: String
        var paragraphs: [TranscriptSegment]
        var draft: LiveMeetingDraft
    }
    @ObservationIgnored private var pendingLayout: MeetingLayout?
    @ObservationIgnored private var layoutTask: Task<Void, Never>?
    var meetingParagraphs: [TranscriptSegment] = []
    var notes = ""
    var status = "Preparing…"
    var error: String?
    var models: ModelCatalog?
    var agents: AgentCatalog?
    var loading = false
    var savingPreference = false
    var operation: String?
    var cancelRequested = false
    var completedURL: URL?
    var notesURL: URL?
    var sourceTitle = ""
    @ObservationIgnored private var installation: CLIInstallation?
    @ObservationIgnored private var activeProcess: CLIProcess?
    @ObservationIgnored private var jobTask: Task<Void, Never>?
    @ObservationIgnored private var pendingInput: String?

    var hasCancellableJob: Bool { operation != nil || dictation.isBusy }
    var busy: Bool { processingBatch || hasCancellableJob || loading || savingPreference || meeting.isActive }
    var canDictate: Bool { !processingBatch && !meeting.isActive && operation == nil && !loading && !savingPreference && dictation.canHold }
    var canGenerateNotes: Bool {
        !busy && completedURL != nil && !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var canCopy: Bool { !busy && !displayedText.isEmpty && (pane == .notes ? notesURL != nil : completedURL != nil) }
    var canStartMeeting: Bool { !busy && installation != nil }
    var canTranscribe: Bool { !busy && installation != nil && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var displayedText: String { pane == .notes ? notes : transcript }
    var hasMeetingIndicator: Bool { meetingIndicatorVisible && (meeting.isActive || automatic.isRunning || automaticMeetingsEnabled) }

    init(installation: CLIInstallation? = nil, controlEnvironment: [String: String]? = nil,
         paste: DictationPaste? = nil, defaults: UserDefaults? = nil) {
        titles = MeetingTitles(defaults: defaults ?? Self.preferences)
        self.paste = paste ?? DictationPaste(defaults: Self.preferences)
        self.installation = installation
        self.controlEnvironment = controlEnvironment
        dictation.onBegin = { [weak self] shortcut in self?.paste.beginClip(shortcut: shortcut) }
        dictation.onCompleted = { [weak self] message in self?.dictationCompleted(message) }
        meeting.onEvent = { [weak self] message in self?.meetingEvent(message) }
        meeting.onCompleted = { [weak self] message in self?.meetingCompleted(message) }
        meeting.onFinished = { [weak self] in
            guard let self else { return }
            flushMeetingLayout()
            status = meeting.status
        }
        meeting.onManualEndRequested = { [weak self] in self?.automatic.suppress() }
        automatic.admit = { [weak self] episode, apps in await self?.admitAutomaticMeeting(episode: episode, apps: apps) ?? false }
        automatic.onMeeting = { [weak self] in self?.meeting.receiveAutomatic($0) }
        automatic.onSessionExit = { [weak self] in self?.meeting.finishAutomatic() }
        automatic.onReservationExpired = { [weak self] in self?.meeting.endAutomatic() }
        automatic.onEnded = { [weak self] message in
            guard let self else { return }
            if meeting.ownsAutomaticSession {
                meeting.endAutomatic(error: message)
            } else if let message, !shuttingDown {
                error = message
            }
        }
    }

    func bootstrap() async {
        guard !loading, installation == nil else { return }
        loading = true
        defer { loading = false }
        do {
            let installation = try CLIInstallation.locate()
            let output = try await CLIProcess().output(executable: installation.executable, arguments: ["--version"])
            let version = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard version.hasPrefix("fscript ") else { throw ClientError("The app's command helper is invalid. Reinstall the app.") }
            self.installation = installation
            dictation.configure(executable: installation.executable, directory: jobDirectory())
            registerDictationShortcut()
            try await refreshModels()
            await refreshAgents()
            await refreshCalendar()
            await refreshAutomaticMeetings()
            if automaticMeetingsEnabled { startAutomaticWatcher() }
            status = "Ready"
            error = nil
            paste.refresh()
        } catch {
            self.installation = nil
            self.error = error.localizedDescription
            status = "Setup needs attention"
        }
        if let pendingInput, installation != nil {
            self.pendingInput = nil
            // Start after bootstrap releases its loading state.
            Task { await Task.yield(); start(pendingInput) }
        }
    }

    private func control(_ arguments: [String]) async throws -> Data {
        guard !shuttingDown, let installation else { throw ClientError("The app is not available.") }
        let id = UUID()
        let process = CLIProcess()
        let task = Task { try await process.output(executable: installation.executable, arguments: arguments, environment: controlEnvironment) }
        controlJobs[id] = (process, task)
        defer { controlJobs[id] = nil }
        return try await task.value
    }

    private func refreshModels() async throws {
        let catalog = try JSONDecoder().decode(ModelCatalog.self, from: await control(["models", "--json"]))
        guard catalog.version == 1 else { throw ClientError("Unsupported model catalog version. Update the app.") }
        models = catalog
    }

    func refreshAgents() async { await refresh(.agents) }
    func refreshCalendar() async { await refresh(.calendar) }
    func refreshAutomaticMeetings() async { await refresh(.automatic) }

    /// A failed refresh preserves the last confirmed value. Passive status reads
    /// never restart a failed watcher or request calendar permission.
    func refresh(_ setting: Setting) async {
        guard installation != nil, !shuttingDown, refreshing.insert(setting).inserted else { return }
        defer { refreshing.remove(setting) }
        do {
            switch setting {
            case .agents:
                let catalog = try JSONDecoder().decode(AgentCatalog.self, from: await control(["agents", "--json"]))
                guard catalog.version == 1 else { throw ClientError("Unsupported agent catalog. Update the app.") }
                agents = catalog
            case .calendar:
                let result = try JSONDecoder().decode(CalendarStatus.self, from: await control(["calendar", "status", "--json"]))
                guard result.version == 1 else { throw ClientError("Unsupported calendar response. Update the app.") }
                calendar = result
            case .automatic:
                let data = try await control(["meeting", "auto", "status", "--json"])
                let result = try JSONDecoder().decode(AutomaticMeetingPreference.self, from: data)
                guard result.version == 1 else { throw ClientError("Unsupported recording preference. Update the app.") }
                automaticMeetingsEnabled = result.enabled
            }
            refreshFailures[setting] = nil
        } catch {
            guard !shuttingDown else { return }
            refreshFailures[setting] = error.localizedDescription
            settingsIssueDismissed = false
        }
    }

    func retrySettings() async {
        for setting in Setting.allCases where refreshFailures[setting] != nil { await refresh(setting) }
    }

    /// The existing CLI inventories local calendars; this never requests access.
    func readCalendarAccounts() async throws -> CalendarStatus {
        let state = try JSONDecoder().decode(CalendarStatus.self, from: await control(["calendar", "--json"]))
        guard state.version == 1 else { throw ClientError("Unsupported calendar response. Update the app.") }
        guard !shuttingDown, !Task.isCancelled else { throw CancellationError() }
        calendar = state
        refreshFailures[.calendar] = nil
        return state
    }

    func setAutomaticMeetings(_ enabled: Bool) {
        guard !loading, !savingPreference, !shuttingDown, installation != nil else { return }
        savingPreference = true
        Task {
            defer { savingPreference = false }
            do {
                let data = try await control(["meeting", "auto", enabled ? "enable" : "disable", "--json"])
                guard !shuttingDown else { return }
                let preference = try JSONDecoder().decode(AutomaticMeetingPreference.self, from: data)
                guard preference.version == 1 else { throw ClientError("Unsupported automatic meeting preference.") }
                refreshFailures[.automatic] = nil
                automaticMeetingsEnabled = preference.enabled
                error = nil
                if preference.enabled { startAutomaticWatcher() }
                else { automatic.stopWatching() }
            } catch { if !shuttingDown { self.error = error.localizedDescription } }
        }
    }

    private func startAutomaticWatcher() {
        guard !shuttingDown, automaticMeetingsEnabled, let installation else { return }
        meetingIndicatorVisible = true
        automatic.start(executable: installation.executable,
            outputDirectory: meetingsDirectory, environment: controlEnvironment)
    }

    private func cancelAutomaticMeeting() {
        automatic.cancel()
        if !shuttingDown { setAutomaticMeetings(false) }
    }

    private func admitAutomaticMeeting(episode: UInt64, apps: [String]) async -> Bool {
        guard automaticMeetingsEnabled, !shuttingDown, !busy else { return false }
        guard meeting.beginAutomatic(stop: { [weak self] in self?.automatic.stopCurrent() },
            cancel: { [weak self] in self?.cancelAutomaticMeeting() }) else { return false }
        dictation.cancel(); dictation.error = nil
        meetingIndicatorVisible = true
        completedURL = nil; notesURL = nil; transcript = ""; notes = ""; meetingParagraphs = []
        pane = .transcript; error = nil; sourceTitle = apps.isEmpty ? "Meeting" : apps.joined(separator: ", ")
        await dictation.shutdown()
        return !shuttingDown && automaticMeetingsEnabled && meeting.state == .starting
    }

    func removeMeetingIndicator() {
        guard hasMeetingIndicator else { return }
        meetingIndicatorVisible = false
        cancelAutomaticMeeting()
        meeting.cancel()
    }

    func prepareToQuit() { shuttingDown = true; paste.cancel(); shortcut = nil; automatic.cancel() }

    func setCalendarNames(_ enabled: Bool) {
        guard !busy, installation != nil else { return }
        savingPreference = true
        status = enabled ? "Connecting calendar… Respond to macOS if prompted." : "Disabling calendar meeting names…"
        Task {
            defer { savingPreference = false }
            do {
                let data = try await control(["calendar", enabled ? "connect" : "disconnect", "--json"])
                guard !shuttingDown else { return }
                let state = try JSONDecoder().decode(CalendarStatus.self, from: data)
                guard state.version == 1 else { throw ClientError("Unsupported calendar response. Update the app.") }
                calendar = state
                refreshFailures[.calendar] = nil
                error = nil
                status = state.name_meetings ? "Calendar meeting names enabled" : "Calendar meeting names disabled"
            } catch {
                guard !shuttingDown else { return }
                self.error = error.localizedDescription
                status = "Calendar setup needs attention"
                await refreshCalendar()
            }
        }
    }

    func vocabulary(_ arguments: [String]) async throws -> Data {
        if arguments.isEmpty { return try await libraryOutput(["vocabulary"]) }
        guard !busy, !dictation.isBusy else { throw ClientError("Finish recording first.") }
        savingPreference = true
        defer { savingPreference = false }
        await dictation.shutdown()
        return try await libraryOutput(["vocabulary"] + arguments)
    }

    func chooseModel(_ name: String) {
        guard !busy else { return }
        savingPreference = true
        Task {
            defer { savingPreference = false }
            do {
                await dictation.shutdown()
                _ = try await control(["models", "set", name, "--json", "--quiet"])
                try await refreshModels()
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }

    func chooseAgent(_ name: String) {
        guard !busy else { return }
        savingPreference = true
        Task {
            defer { savingPreference = false }
            do {
                _ = try await control(["agents", "set", name, "--json", "--quiet"])
                await refreshAgents()
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }

    func resetModel() {
        guard !busy else { return }
        savingPreference = true
        Task {
            defer { savingPreference = false }
            do {
                await dictation.shutdown()
                let installation = try CLIInstallation.locate()
                _ = try await CLIProcess().output(executable: installation.executable, arguments: ["models", "reset", "--quiet"])
                self.installation = installation
                try await refreshModels()
                status = "Ready"
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }

    func openFile() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "Transcribe audio or video"
        panel.allowedContentTypes = [.audio, .movie, .data]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.begin { response in
            if response == .OK { Task { @MainActor in self.importSources(panel.urls.map(\.path)) } }
        }
    }

    func pasteLink() {
        guard !busy else { return }
        guard let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "Copy a video or audio URL first."
            return
        }
        start(text)
    }

    func open(_ url: URL) { start(url.isFileURL ? url.path : url.absoluteString) }

    func start(_ source: String? = nil) {
        guard !busy else {
            if loading, let source { pendingInput = source }
            return
        }
        if let source { input = source.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let installation else { pendingInput = input; return }
        guard canTranscribe else { return }
        let source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        meeting.clearPresentation()
        meetingParagraphs = []
        let process = CLIProcess()
        activeProcess = process
        operation = "Transcribing"
        cancelRequested = false
        completedURL = nil
        notesURL = nil
        transcript = ""
        notes = ""
        pane = .transcript
        sourceTitle = URL(string: source)?.lastPathComponent.nonempty ?? URL(fileURLWithPath: source).lastPathComponent
        status = "Preparing transcription…"
        error = nil
        let range = rangeArguments()
        jobTask = Task {
            defer { finishOperation() }
            do {
                await dictation.shutdown()
                let directory = jobDirectory()
                let output = directory.appendingPathComponent("transcript.json")
                let arguments = ["--stream", "--json", "--output", output.path] + range + ["--", source]
                var decoder = TranscriptStreamDecoder()
                var diagnostics = Data()
                var status: Int32?
                for try await event in process.events(executable: installation.executable, arguments: arguments) {
                    switch event {
                    case .stdout(let bytes):
                        for message in try decoder.append(bytes) {
                            switch message.type {
                            case "ready": self.status = "Transcribing…"
                            case "update": transcript = message.data.text ?? transcript
                            case "completed": transcript = message.data.result?.readingText ?? transcript
                            default: break
                            }
                        }
                    case .stderr(let bytes):
                        diagnostics.append(bytes)
                        if diagnostics.count > 8192 { diagnostics = Data(diagnostics.suffix(8192)) }
                    case .exited(let code): status = code
                    }
                }
                if cancelRequested { self.status = "Cancelled · partial text retained"; return }
                do { try decoder.finish(exitStatus: status ?? 1) }
                catch {
                    let details = String(decoding: diagnostics, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    if let message = decoder.errorMessage {
                        throw ClientError(details.isEmpty || details.contains(message) ? message : "\(message)\n\n\(details)")
                    }
                    if details.hasPrefix("error: ") { throw ClientError(String(details.dropFirst(7))) }
                    throw ClientError(details.isEmpty ? error.localizedDescription : details)
                }
                completedURL = output
                self.status = "Complete · saved locally"
            } catch {
                process.cancel()
                if cancelRequested { status = "Cancelled · partial text retained" }
                else { self.error = error.localizedDescription; status = "Transcription failed" }
            }
        }
    }

    func registerDictationShortcut() {
        registerDictationShortcut(using: DictationShortcut.init)
    }

    func registerDictationShortcut(using register: (@escaping (Bool) -> Void) -> DictationShortcut?) {
        guard shortcut == nil, !shuttingDown else { return }
        shortcutAttempted = true
        shortcut = register { [weak self] pressed in self?.holdShortcut(pressed) }
    }

    func holdShortcut(_ pressed: Bool) {
        guard !pressed || (!shuttingDown && canDictate && !dictation.isBusy) else { return }
        dictation.holdShortcut(pressed)
    }

    func toggleDictation() {
        guard canDictate else { return }
        dictation.accessiblePress()
    }

    func startMeeting(savedDirectory: URL? = nil) {
        guard !busy, let installation else { return }
        automatic.suppress()
        dictation.cancel()
        dictation.error = nil
        meetingIndicatorVisible = true
        completedURL = nil; notesURL = nil; transcript = ""; notes = ""; meetingParagraphs = []
        pane = .transcript; error = nil; sourceTitle = savedDirectory == nil ? "Meeting" : "Saved meeting"
        meeting.start(executable: installation.executable, outputDirectory: meetingsDirectory, savedDirectory: savedDirectory) { [weak self] in
            await self?.dictation.shutdown()
        }
    }

    var meetingsDirectory: URL { dataDirectory().appendingPathComponent("meetings", isDirectory: true) }

    func openLastMeeting() {
        guard canStartMeeting else { return }
        let root = meetingsDirectory
        let previousStatus = status
        operation = "Finding meeting"
        cancelRequested = false
        status = "Finding last meeting…"
        error = nil
        jobTask = Task {
            let scan = Task.detached(priority: .userInitiated) { try SavedMeeting.latestWithSpeech(in: root) }
            let result = await withTaskCancellationHandler { await scan.result } onCancel: { scan.cancel() }
            finishOperation()
            status = previousStatus
            guard !cancelRequested, !shuttingDown else { return }
            switch result {
            case .success(let directory?):
                openMeeting(directory)
            case .success(nil):
                section = .history
                showingHome = true
                historyMessage = "No completed meeting with speech was found. Choose Transcribe audio on a recording below, or record a new meeting."
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }

    var awaitingSavedTranscription: Bool {
        meeting.directory != nil && !meeting.isActive && operation == nil &&
            completedURL == nil && displayedText.isEmpty
    }

    func openMeeting(_ directory: URL) {
        let reviewed = directory.appendingPathComponent("reviewed.json")
        let document = SavedMeeting.regularFile(reviewed) ? reviewed : directory.appendingPathComponent("transcript.json")
        openDocument(document, title: nil, isMeeting: true, session: directory)
    }

    func openDocument(_ document: URL, title: String?, isMeeting: Bool, seconds: Double? = nil, showNotes: Bool = false, session: URL? = nil) {
        guard canStartMeeting, let installation else { return }
        let directory = session ?? document.deletingLastPathComponent()
        let hasTranscript = SavedMeeting.regularFile(document)
        guard hasTranscript || (isMeeting && SavedMeeting.hasSavedAudio(in: directory)) else {
            error = "This meeting has no available transcript or audio. Choose another meeting in History."
            return
        }
        showingHome = false
        historyMessage = nil
        meeting.clearPresentation()
        meeting.directory = isMeeting ? directory : nil
        completedURL = nil; notesURL = nil; transcript = ""; notes = ""; meetingParagraphs = []; pane = .transcript
        sourceTitle = title ?? "Saved meeting"; error = nil
        guard hasTranscript else {
            status = "Recording saved on this Mac"
            return
        }
        let process = CLIProcess()
        activeProcess = process; operation = "Opening meeting"; cancelRequested = false
        status = "Opening saved meeting…"
        jobTask = Task {
            defer { finishOperation() }
            do {
                await dictation.shutdown()
                let data = try await process.output(executable: installation.executable, arguments: ["export", document.path, "--format", "json", "--stdout", "--quiet"])
                guard !cancelRequested else { status = "Cancelled"; return }
                let result = try JSONDecoder().decode(TranscriptSnapshot.self, from: data)
                transcript = result.readingText; meetingParagraphs = result.readingParagraphs; completedURL = document
                sourceTitle = title ?? result.meeting?.calendar_event?.title.nonempty ?? MeetingTitle.read(in: directory) ?? "Saved meeting"
                meeting.manifest = isMeeting ? result.meeting : nil
                let saved = directory.appendingPathComponent("notes.md")
                if SavedMeeting.regularFile(saved), let content = try? String(contentsOf: saved, encoding: .utf8) {
                    notes = content
                    notesURL = saved
                    if showNotes { pane = .notes }
                }
                find.pendingTime = showNotes ? nil : seconds
                status = document.lastPathComponent == "reviewed.json" ? "Reviewed copy · notes may predate edits" : (isMeeting ? "Saved meeting opened" : "Saved transcript opened")
            } catch {
                if !cancelRequested { self.error = error.localizedDescription; status = "Saved audio needs attention" }
            }
        }
    }

    func openSavedMeeting() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "Transcribe saved meeting audio"
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = meetingsDirectory
        panel.begin { response in
            if response == .OK, let url = panel.url { Task { @MainActor in self.startMeeting(savedDirectory: url) } }
        }
    }

    func retrySavedMeeting() {
        if let directory = meeting.directory { startMeeting(savedDirectory: directory) }
    }

    private func meetingEvent(_ message: MeetingEvent) {
        if let title = message.data.manifest?.calendar_event?.title.nonempty { sourceTitle = title }
        if message.type == "started" { meetingDraft = LiveMeetingDraft() }
        if message.type == "update" {
            let next = message.data.conversation?.readingParagraphs ?? message.data.segments ?? []
            var draft = pendingLayout?.draft ?? meetingDraft
            draft.update(segments: message.data.conversation?.segments ?? next,
                         paragraphs: next, through: message.data.committed_through_s)
            pendingLayout = MeetingLayout(text: message.data.conversation?.text ?? message.data.text ?? transcript,
                                          paragraphs: next, draft: draft)
            let reflows = next.count != meetingParagraphs.count || next.last?.speaker != meetingParagraphs.last?.speaker
            // A speaker update often retracts a new break within a few frames.
            // Hold only layout changes, with a fixed deadline even under load.
            if layoutTask != nil || (meeting.state == .recording && !meetingParagraphs.isEmpty && reflows) {
                if layoutTask == nil {
                    layoutTask = Task { [weak self] in
                        do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                        self?.flushMeetingLayout()
                    }
                }
            } else {
                flushMeetingLayout()
            }
        }
        if message.type == "completed" {
            pendingLayout = nil
            flushMeetingLayout()
            meetingDraft = LiveMeetingDraft()
            transcript = message.data.result?.readingText ?? transcript
            meetingParagraphs = message.data.result?.readingParagraphs ?? []
        }
    }

    private func flushMeetingLayout() {
        layoutTask?.cancel()
        layoutTask = nil
        guard let next = pendingLayout else { return }
        pendingLayout = nil
        transcript = next.text
        meetingParagraphs = next.paragraphs
        meetingDraft = next.draft
    }

    private func meetingCompleted(_ message: MeetingEvent) {
        let calendarTitle = message.data.result?.meeting?.calendar_event?.title.trimmingCharacters(in: .whitespacesAndNewlines).nonempty
        let savedTitle = meeting.directory.flatMap { MeetingTitle.read(in: $0) }
        sourceTitle = calendarTitle ?? savedTitle ?? sourceTitle
        completedURL = message.data.output_path.map { URL(fileURLWithPath: $0) }
        transcript = message.data.result?.readingText ?? transcript
        meetingParagraphs = message.data.result?.readingParagraphs ?? []
        status = meeting.status
        // Only new captures opt into automatic sharing, never opens, replays or file jobs.
        if meeting.recordingStartedAt != nil, calendarTitle == nil, savedTitle == nil {
            generateMeetingTitle()
        }
    }

    func generateMeetingTitle() {
        guard let document = completedURL, let directory = meeting.directory,
              directory.appendingPathComponent("transcript.json").path == document.path,
              !titles.agent.isEmpty, !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
            let title = await titles.generate(document: document) { try await self.control($0) }
            guard !shuttingDown, let title, completedURL == document else { return }
            sourceTitle = title
        }
    }

    private func rangeArguments() -> [String] {
        switch rangeMode {
        case .all: return []
        case .last: return ["--last", rangeLast]
        case .interval:
            var result: [String] = []
            if !rangeStart.isEmpty { result += ["--start", rangeStart] }
            if !rangeEnd.isEmpty { result += ["--end", rangeEnd] }
            return result
        }
    }

    func cancel() {
        if meeting.isActive { meeting.cancel(); return }
        if dictation.isBusy {
            paste.cancel()
            dictation.cancel()
            return
        }
        if activeProcess == nil { jobTask?.cancel() }
        cancelRequested = true; status = "Stopping…"; activeProcess?.cancel()
    }

    func shutdown() async {
        prepareToQuit()
        let pendingControls = Array(controlJobs.values)
        for job in pendingControls { job.process.cancel() }
        meeting.cancel()
        activeProcess?.cancel()
        cancelRequested = true
        await dictation.shutdown()
        await automatic.shutdown()
        await meeting.shutdown()
        await jobTask?.value
        for job in pendingControls { _ = try? await job.task.value }
    }

    private func dictationCompleted(_ event: RecordingEvent) {
        guard operation == nil, !meeting.isActive, !shuttingDown else { return }
        guard let text = event.data.result?.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            paste.cancel()
            dictation.error = "No speech recognized during dictation."
            return
        }
        if !paste.deliver(text) {
            let recovery = event.data.output_path.map { "\nSaved dictation: \($0)" } ?? ""
            dictation.error = "Could not copy the dictation to the clipboard." + recovery
        }
    }

    private func finishOperation() { activeProcess = nil; jobTask = nil; operation = nil }

    private func dataDirectory() -> URL {
        let root = (controlEnvironment ?? ProcessInfo.processInfo.environment)["FSCRIPT_APP_DATA_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("fast-transcript/desktop", isDirectory: true)
        return root
    }

    private func jobDirectory() -> URL {
        // Rust creates the destination and writes the completed document atomically.
        return dataDirectory().appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    #if DEBUG
    static func previewMeeting(recording: Bool) -> Workspace {
        let workspace = Workspace()
        workspace.installation = CLIInstallation(executable: URL(fileURLWithPath: "/preview/fscript"))
        workspace.status = "Ready"
        if recording {
            workspace.meeting.state = .recording
            workspace.meeting.status = "Recording meeting · microphone and system audio"
            workspace.sourceTitle = "Meeting"
            workspace.transcript = "Microphone: Let's agree on next steps.\nSystem: I'll prepare the draft."
        }
        return workspace
    }
    #endif

    func generateNotes() {
        guard canGenerateNotes, let completedURL, let installation else { return }
        let process = CLIProcess()
        activeProcess = process
        operation = "Creating notes"
        cancelRequested = false
        status = "Creating notes…"
        error = nil
        jobTask = Task {
            defer { finishOperation() }
            do {
                await dictation.shutdown()
                let output = completedURL.deletingLastPathComponent().appendingPathComponent("notes.md")
                let data = try await process.output(executable: installation.executable, arguments: ["notes", completedURL.path, "--template", noteTemplate, "--output", output.path, "--json"])
                if cancelRequested { status = "Notes cancelled"; return }
                notes = try JSONDecoder().decode(NotesResponse.self, from: data).notes
                notesURL = output
                pane = .notes
                status = "Notes saved locally"
            } catch {
                status = cancelRequested ? "Notes cancelled" : "Could not create notes"
                if !cancelRequested { self.error = error.localizedDescription }
            }
        }
    }

    func copy() {
        guard canCopy, let installation else { return }
        let source = pane == .notes ? notesURL : completedURL
        guard let source else { return }
        let format = pane == .notes ? "markdown" : meetingParagraphs.isEmpty ? "compact" : "plain"
        let process = CLIProcess()
        activeProcess = process; operation = "Copying"; cancelRequested = false
        jobTask = Task {
            defer { finishOperation() }
            do {
                _ = try await process.output(executable: installation.executable, arguments: ["export", source.path, "--format", format, "--copy", "--quiet"])
                status = "Copied"
            } catch { if !cancelRequested { self.error = error.localizedDescription } }
        }
    }

    var exportName: String {
        let kind = pane == .notes ? "Notes" : "Transcript"
        guard let directory = meeting.directory else { return kind }

        // The session folder survives reopening and re-running recognition.
        let digest = SHA256.hash(data: Data(directory.lastPathComponent.utf8))
        let identifier = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        var parts: [String] = []
        if let millis = meeting.manifest?.started_at_unix_ms {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
            parts.append(formatter.string(from: Date(timeIntervalSince1970: Double(millis) / 1000)))
        }
        let title = meeting.manifest?.calendar_event?.title.nonempty ?? MeetingTitle.read(in: directory) ?? ""
        let separators = CharacterSet.controlCharacters.union(.whitespacesAndNewlines)
            .union(CharacterSet(charactersIn: "/:\\"))
        let cleaned = title.components(separatedBy: separators).filter { !$0.isEmpty }.joined(separator: " ")
        var shortTitle = ""
        for character in cleaned {
            guard shortTitle.utf8.count + character.utf8.count <= 140 else { break }
            shortTitle.append(character)
        }
        parts.append(shortTitle.isEmpty ? "Meeting" : shortTitle)
        parts.append(kind)
        parts.append(identifier)
        return parts.joined(separator: " - ")
    }

    func export(_ format: ExportFormat = .text) {
        guard !busy, let completedURL, let installation else { return }
        let panel = NSSavePanel()
        let exportingNotes = pane == .notes
        let ext = exportingNotes ? "md" : format.fileExtension
        panel.title = exportingNotes ? "Export notes" : "Export transcript"
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        // AppKit supplies the selected type's suffix; supplying it twice can
        // produce names such as Transcript.srt.srt for dynamic UTTypes.
        panel.nameFieldStringValue = exportName
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let target = panel.url else { return }
            Task { @MainActor in
                guard !self.busy else { return }
                let process = CLIProcess()
                self.activeProcess = process
                self.operation = "Exporting"
                self.cancelRequested = false
                defer { self.finishOperation() }
                do {
                    if exportingNotes {
                        // Notes are already Markdown produced by the shared notes job.
                        // The save action uses the CLI's atomic delivery, like transcripts.
                        guard let notesURL = self.notesURL else { return }
                        _ = try await process.output(executable: installation.executable, arguments: ["export", notesURL.path, "--format", "markdown", "--output", target.path])
                    } else {
                        _ = try await process.output(executable: installation.executable, arguments: ["export", completedURL.path, "--format", format.rawValue, "--output", target.path])
                    }
                    self.status = "Exported \(target.lastPathComponent)"
                    self.error = nil
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

private extension String {
    var nonempty: String? { isEmpty ? nil : self }
}
