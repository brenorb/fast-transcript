import AppKit
import FastTranscriptClient
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ContentView: View {
    @Bindable var workspace: Workspace
    @State private var advanced = false
    @State private var dropTarget = false
    @State private var calendarAccounts = false
    @State private var reviewing = false

    var body: some View {
        ZStack {
            if !workspace.atHome || workspace.hasDocument {
                VStack(spacing: 0) {
                    inputControls
                    Divider()
                    document
                    if !workspace.meeting.isActive {
                        Divider()
                        footer
                    }
                }
                .opacity(workspace.atHome ? 0 : 1)
                .disabled(workspace.atHome)
                .allowsHitTesting(!workspace.atHome)
                .accessibilityHidden(workspace.atHome)
            }
            if workspace.atHome {
                VStack(spacing: 0) {
                    notices.padding(.horizontal, 16)
                    GeometryReader { area in
                        ScrollView {
                            WorkspaceHome(workspace: workspace, advanced: $advanced, settings: meetingSettings) {
                                workspace.showingHome = false
                            }
                            .frame(height: max(440, area.size.height))
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                    if workspace.busy || (workspace.status != "Ready" && !workspace.hasDocument) {
                        footer
                    }
                }
            }
        }
        .frame(minWidth: 720, minHeight: 500)
        .onChange(of: !workspace.atHome && workspace.completedURL != nil && !workspace.displayedText.isEmpty,
                  initial: true) { _, visible in workspace.find.available = visible }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay { if dropTarget { RoundedRectangle(cornerRadius: 12).stroke(.tint, lineWidth: 3).padding(8).allowsHitTesting(false) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !workspace.busy { Task { await workspace.refreshCalendar() } }
        }
        .background(WindowCloseObserver { workspace.dictation.windowClosed(origin: "native-main-window") }.frame(width: 0, height: 0).allowsHitTesting(false))
        .onDisappear { workspace.dictation.windowClosed(origin: "view-disappeared") }
        .onChange(of: workspace.completedURL) { workspace.showingHome = false }
        .onChange(of: workspace.meeting.isActive) { workspace.showingHome = false }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $dropTarget, perform: acceptDrop)
        .sheet(isPresented: $workspace.showingBatch) { BatchPanel(workspace: workspace) }
        .sheet(isPresented: $workspace.showingLibrary) { LibraryPanel(workspace: workspace) }
        .sheet(isPresented: $reviewing) {
            if let url = workspace.completedURL { ReviewPanel(workspace: workspace, document: url) }
        }
        .sheet(isPresented: $calendarAccounts) { CalendarAccountsView(workspace: workspace) }
    }

    private var inputControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if workspace.meeting.isActive {
                HStack(spacing: 12) {
                    MeetingHeader(meeting: workspace.meeting, title: workspace.sourceTitle)
                    meetingSettings
                }
            } else {
                HStack(spacing: 12) {
                    Button("Home", systemImage: "sidebar.left") { workspace.showingHome = true }
                        .disabled(workspace.busy)
                    DocumentTitle(workspace: workspace)
                    if workspace.completedURL != nil && workspace.pane == .transcript {
                        Button("Review…", systemImage: "pencil") { reviewing = true }
                            .disabled(workspace.busy)
                    }
                    if workspace.hasCancellableJob { cancelButton }
                    meetingSettings
                }
                if let url = workspace.completedURL, let directory = workspace.meeting.directory,
                   workspace.pane == .transcript, !reviewing, !workspace.showingLibrary {
                    if SavedMeeting.hasSavedAudio(in: directory) {
                        MeetingPlayback(workspace: workspace, directory: directory).id(url)
                    } else if SavedMeeting.regularFile(directory.appendingPathComponent(".audio-archive")) {
                        Text("Audio archived · Restore it in Library → Storage").foregroundStyle(.secondary)
                    }
                }
                if let range = workspace.rangeSummary {
                    Button("File range · \(range)", systemImage: "scissors") {
                        workspace.section = .transcribe
                        advanced = true
                        workspace.showingHome = true
                    }
                    .buttonStyle(.link).disabled(workspace.busy)
                    .accessibilityIdentifier("activeFileRange")
                }
            }
            if workspace.pane == .transcript {
                let meeting = workspace.meeting
                if let document = workspace.completedURL, let detail = workspace.titles.failures[document] {
                    NoticeBanner(kind: .warning, title: "Automatic naming failed", message: detail,
                                 guidance: "Check the agent in Settings. Your transcript is saved.",
                                 dismiss: { workspace.titles.failures[document] = nil }) {
                        Button("Retry naming", action: workspace.generateMeetingTitle)
                            .disabled(workspace.titles.agent.isEmpty)
                    }
                }
                AudioWarnings(warnings: meeting.coverageWarnings, dismiss: meeting.dismissCoverage,
                              showText: showNearbyText)
                if let warning = meeting.recognitionWarning {
                    NoticeBanner(kind: .warning, title: warning.title, message: warning.reason,
                                 guidance: warning.action, dismiss: { meeting.recognitionWarning = nil }) {}
                        .accessibilityIdentifier("meetingRecognitionWarning")
                }
            }
            notices
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private var showNearbyText: ((Double) -> Void)? {
        guard workspace.completedURL != nil, !workspace.meetingParagraphs.isEmpty else { return nil }
        return workspace.find.showNearbyText
    }

    @ViewBuilder private var notices: some View {
        Group {
            if let error = workspace.dictation.error {
                errorBanner(error) { workspace.dictation.error = nil }
            } else if let error = workspace.error {
                errorBanner(error) { workspace.error = nil }
            } else if let error = workspace.meeting.error {
                errorBanner(error) { workspace.meeting.error = nil }
            } else if !workspace.meeting.isActive && workspace.paste.needsAccess {
                errorBanner("Allow Fast Transcript in System Settings → Privacy & Security → Accessibility. Until then, press ⌘V to paste your dictation.", showSettings: true) {
                    workspace.paste.needsAccess = false
                }
            }
        }
    }

    private var cancelButton: some View {
        Button("Cancel", systemImage: "stop.fill", action: workspace.cancel)
            .disabled((workspace.operation != nil && workspace.cancelRequested) || workspace.dictation.state == .stopping)
            .accessibilityIdentifier("cancelJob")
    }

    private var meetingSettings: some View {
        Menu {
            Toggle("Record calls automatically", isOn: Binding(get: { workspace.automaticMeetingsEnabled }, set: { workspace.setAutomaticMeetings($0) }))
                .disabled(workspace.savingPreference || workspace.loading || workspace.refreshing.contains(.automatic))
            Text(workspace.automatic.status)
            if workspace.refreshFailures[.automatic] != nil {
                Button("Recording status unavailable · Retry") { Task { await workspace.refreshAutomaticMeetings() } }
            }
            Divider()
            Toggle("Use calendar meeting names", isOn: Binding(get: { workspace.calendar?.name_meetings ?? false }, set: { workspace.setCalendarNames($0) }))
                .disabled(workspace.busy || workspace.refreshing.contains(.calendar) || workspace.calendar?.supported == false)
            Text("Calendar access: \(workspace.calendar?.authorization.replacingOccurrences(of: "_", with: " ") ?? "unavailable")")
            Button("Calendar accounts…") { calendarAccounts = true }
                .accessibilityIdentifier("calendarAccounts")
            if workspace.refreshFailures[.calendar] != nil {
                Text("Calendar status couldn’t be refreshed. Check Settings for details.")
            }
            Button("Automatic meeting names…") {
                workspace.section = .preferences
                workspace.showingHome = true
            }.disabled(workspace.busy)
            Button("Refresh calendar status") { Task { await workspace.refreshCalendar() } }
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Meeting settings")
        .accessibilityLabel("Meeting settings")
        .accessibilityIdentifier("meetingSettings")
    }

    private var document: some View {
        VStack(spacing: 0) {
            if workspace.awaitingSavedTranscription {
                ContentUnavailableView {
                    Label("Saved recording", systemImage: "waveform")
                } description: {
                    Text("No transcript is available. You can transcribe the saved audio on this Mac.")
                } actions: {
                    retryMeetingButton.buttonStyle(.borderedProminent)
                }
            } else if workspace.displayedText.isEmpty {
                ContentUnavailableView {
                    Label(emptyDocumentTitle, systemImage: "waveform")
                } description: {
                    Text(workspace.meeting.isActive ? "Microphone and system audio are saved locally. Live text appears as it is recognized." : workspace.completedURL != nil ? "Check the audio source or choose another recording." : "Open a file, paste a link, or record a meeting. Speech is transcribed on this Mac.")
                }
            } else if let url = workspace.completedURL, !workspace.meeting.isActive {
                SearchableDocument(text: workspace.displayedText,
                                   paragraphs: workspace.pane == .transcript ? workspace.meetingParagraphs : [],
                                   find: workspace.find)
                    .id(url)
                    .id(workspace.pane)
            } else {
                TranscriptReader(
                    initiallyFollowing: workspace.pane == .transcript && (workspace.meeting.isActive || workspace.operation == "Transcribing"),
                    liveMeeting: workspace.pane == .transcript && workspace.meeting.isActive
                ) {
                    if workspace.pane == .transcript && !workspace.meetingParagraphs.isEmpty {
                        // Following and detaching both depend on real offsets. A lazy
                        // stack revises its height estimates as earlier rows appear.
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(Array(workspace.meetingParagraphs.enumerated()), id: \.offset) { index, segment in
                                VStack(alignment: .leading, spacing: 5) {
                                    if let speaker = segment.speaker {
                                        Text(speaker).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    }
                                    Text(workspace.meeting.isActive
                                         ? workspace.meetingDraft.styled(segment.text, at: index)
                                         : AttributedString(segment.text))
                                        .font(.system(size: 17)).lineSpacing(6).textSelection(.enabled)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("meetingParagraph-\(index)")
                            }
                        }
                        .frame(maxWidth: 760, alignment: .leading)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("meetingTranscript")
                    } else {
                        Text(workspace.displayedText)
                            .font(.system(size: 16))
                            .lineSpacing(5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                            .accessibilityIdentifier("transcriptText")
                    }
                }
                .id(workspace.pane)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyDocumentTitle: String {
        if workspace.meeting.state == .recording { return "Listening for speech" }
        if workspace.meeting.isActive { return "Preparing your transcript" }
        if workspace.completedURL != nil { return "No speech recognized" }
        return workspace.operation == nil ? "Drop audio or video" : "Preparing your transcript"
    }

    private var retryMeetingButton: some View {
        Button("Transcribe saved audio", action: workspace.retrySavedMeeting)
            .disabled(workspace.busy)
            .accessibilityIdentifier("retryMeeting")
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if workspace.busy { ProgressView().controlSize(.small) }
            let status = workspace.dictation.isBusy ? workspace.dictation.title : workspace.status
            Text(status).font(.body)
                .lineLimit(2).help(status).accessibilityIdentifier("jobStatus")
            Spacer()
            if workspace.atHome && workspace.dictation.isBusy { cancelButton }
            if workspace.completedURL == nil, workspace.meeting.directory != nil,
               !workspace.busy, !workspace.awaitingSavedTranscription, !workspace.atHome {
                retryMeetingButton
            }
            if !workspace.atHome && workspace.completedURL != nil {
                Menu {
                    Picker("Notes template", selection: $workspace.noteTemplate) {
                        ForEach(["meeting", "technical", "lecture", "interview", "business"], id: \.self) {
                            Text($0.capitalized).tag($0)
                        }
                    }
                } label: { Image(systemName: "list.bullet.rectangle") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Notes template · " + workspace.noteTemplate).accessibilityLabel("Notes template")
                NotesAgentMenu(workspace: workspace)
                Button("Create notes", systemImage: "sparkles", action: workspace.generateNotes)
                    .disabled(!workspace.canGenerateNotes)
                    .accessibilityIdentifier("createNotes")
                    .help("Create a summary and action items using your selected external agent.")
                Button("Copy", systemImage: "doc.on.doc", action: workspace.copy)
                    .disabled(!workspace.canCopy)
                    .accessibilityIdentifier("copyDocument")
                HStack(spacing: 0) {
                    Button("Export…", action: { workspace.export() })
                        .accessibilityIdentifier("exportDocument")
                    if workspace.pane == .transcript {
                        Menu {
                            ForEach(ExportFormat.allCases) { format in
                                Button(format.title) { workspace.export(format) }
                            }
                        } label: { Image(systemName: "chevron.down") }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .accessibilityLabel("Export format")
                    }
                }
                .disabled(workspace.busy)
            }
        }
        .padding(16)
    }

    private func errorBanner(_ message: String, showSettings: Bool = false, dismiss: @escaping () -> Void) -> some View {
        NoticeBanner(kind: .error, title: "", message: message, dismiss: dismiss) {
            if showSettings {
                Button("Open Accessibility Settings", action: workspace.paste.showSettings)
                    .accessibilityIdentifier("openPasteSettings")
            }
        }
        .accessibilityIdentifier("errorMessage")
    }

    private func acceptDrop(_ providers: [NSItemProvider], _ location: CGPoint) -> Bool {
        guard !workspace.busy, let provider = providers.first else { return false }
        if providers.count > 1 {
            let type = UTType.fileURL.identifier
            guard providers.allSatisfy({ $0.hasItemConformingToTypeIdentifier(type) }) else { return false }
            let group = DispatchGroup()
            let paths = BatchDrop(count: providers.count)
            for (index, item) in providers.enumerated() {
                group.enter()
                item.loadItem(forTypeIdentifier: type) { value, _ in
                    let source = droppedMediaSource(value, typeIdentifier: type)
                    Task { @MainActor in
                        paths.items[index] = source
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) {
                let results = paths.items.compactMap { $0 }
                if results.count == providers.count { workspace.importSources(results) }
                else { workspace.error = "One or more dropped files could not be opened." }
            }
            return true
        }
        // Start loading inside the drop callback, as required by NSItemProvider.
        for type in [UTType.fileURL, .url, .plainText] where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            provider.loadItem(forTypeIdentifier: type.identifier) { item, _ in
                if let source = droppedMediaSource(item, typeIdentifier: type.identifier) {
                    Task { @MainActor in workspace.importSources([source]) }
                } else {
                    Task { @MainActor in workspace.error = "The dropped item did not contain a readable file path or media URL." }
                }
            }
            return true
        }
        return false
    }
}

@MainActor
private struct DocumentTitle: View {
    @Bindable var workspace: Workspace

    var body: some View {
        HStack {
            Text(workspace.sourceTitle)
                .font(.headline).lineLimit(1).truncationMode(.middle)
                .help(workspace.sourceTitle)
            if let url = workspace.completedURL, workspace.titles.pending.contains(url) {
                ProgressView().controlSize(.small)
                Text("Naming meeting…")
            }
            Spacer()
            if !workspace.notes.isEmpty {
                Picker("Document", selection: $workspace.pane) {
                    ForEach(DocumentPane.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 190)
                .accessibilityIdentifier("documentPicker")
            }
        }
    }
}

#if DEBUG
#Preview("Ready") {
    ContentView(workspace: Workspace.previewMeeting(recording: false))
}
#Preview("Meeting recording") {
    ContentView(workspace: Workspace.previewMeeting(recording: true))
}
#endif

@MainActor
private final class BatchDrop {
    var items: [String?]
    init(count: Int) { items = Array(repeating: nil, count: count) }
}
