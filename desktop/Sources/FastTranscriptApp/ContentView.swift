import AppKit
import FastTranscriptClient
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ContentView: View {
    @Bindable var workspace: Workspace
    @State private var showInputs = false
    @State private var advanced = false
    @State private var dropTarget = false
    @State private var calendarAccounts = false

    private var savedMeeting: Bool {
        workspace.completedURL != nil && workspace.meeting.directory != nil && !workspace.meeting.isActive
    }

    var body: some View {
        VStack(spacing: 0) {
            inputControls
            Divider()
            document
            if !workspace.meeting.isActive {
                Divider()
                footer
            }
        }
        .frame(minWidth: 720, minHeight: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay { if dropTarget { RoundedRectangle(cornerRadius: 12).stroke(.tint, lineWidth: 3).padding(8).allowsHitTesting(false) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in workspace.dictation.releasePhysicalHold() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !workspace.busy { Task { await workspace.refreshCalendar() } }
        }
        .background(WindowCloseObserver { workspace.dictation.windowClosed(origin: "native-main-window") }.frame(width: 0, height: 0).allowsHitTesting(false))
        .onDisappear { workspace.dictation.windowClosed(origin: "view-disappeared") }
        .onChange(of: workspace.completedURL) { showInputs = false }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $dropTarget, perform: acceptDrop)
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
                if savedMeeting {
                    HStack(spacing: 12) {
                        DocumentTitle(workspace: workspace)
                        if !showInputs && workspace.hasCancellableJob {
                            cancelButton
                        }
                        Button(showInputs ? "Hide inputs" : "Show inputs",
                               systemImage: showInputs ? "chevron.up" : "chevron.down") {
                            showInputs.toggle()
                        }
                        .disabled(workspace.busy)
                        .help("Show or hide file, meeting and dictation controls.")
                        .accessibilityIdentifier("toggleInputs")
                        meetingSettings
                    }
                    if !showInputs, let range = workspace.rangeSummary {
                        Button("File range · \(range)", systemImage: "scissors") {
                            advanced = true
                            showInputs = true
                        }
                        .buttonStyle(.link)
                        .disabled(workspace.busy)
                        .help("This range applies to the next file you open or drop. Click to edit.")
                        .accessibilityIdentifier("activeFileRange")
                    }
                }
                if !savedMeeting || showInputs {
                    HStack(spacing: 8) {
                        TextField("Media URL or file path", text: $workspace.input)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("mediaInput")
                            .onSubmit { workspace.start() }
                            .disabled(workspace.busy)
                        if workspace.hasCancellableJob {
                            cancelButton
                        } else {
                            Button("Transcribe", systemImage: "waveform", action: { workspace.start() })
                                .buttonStyle(.borderedProminent)
                                .disabled(!workspace.canTranscribe)
                                .accessibilityIdentifier("transcribe")
                        }
                    }
                    HStack {
                        SourceActions(workspace: workspace)
                        Spacer()
                        if !savedMeeting { meetingSettings }
                    }
                    TranscriptionOptions(workspace: workspace, expanded: $advanced)
                    Divider()
                    DictationControls(workspace: workspace)
                }
            }
            if workspace.meeting.coverageChanged {
                Label("Audio coverage may be incomplete. Review the saved meeting for interruptions or device changes.", systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("meetingCoverage")
            }
            if let warning = workspace.meeting.recognitionWarning {
                Text(warning).font(.caption).foregroundStyle(.secondary)
            }
            if let error = workspace.error ?? workspace.meeting.error ?? workspace.dictation.error {
                errorBanner(error) {
                    workspace.error = nil; workspace.dictation.error = nil; workspace.meeting.error = nil
                }
            } else if !workspace.meeting.isActive && workspace.paste.needsAccess {
                errorBanner("Allow Fast Transcript in System Settings → Privacy & Security → Accessibility. Until then, press ⌘V to paste your dictation.", showSettings: true) {
                    workspace.paste.needsAccess = false
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, workspace.meeting.isActive || savedMeeting ? 12 : 20)
    }

    private var cancelButton: some View {
        Button("Cancel", systemImage: "stop.fill", action: workspace.cancel)
            .disabled((workspace.operation != nil && workspace.cancelRequested) || workspace.dictation.state == .stopping)
            .accessibilityIdentifier("cancelJob")
    }

    private var meetingSettings: some View {
        Menu {
            Toggle("Record calls automatically", isOn: Binding(get: { workspace.automaticMeetingsEnabled }, set: { workspace.setAutomaticMeetings($0) }))
                .disabled(workspace.savingPreference || workspace.loading)
            Text(workspace.automatic.status)
            Divider()
            Toggle("Use calendar meeting names", isOn: Binding(get: { workspace.calendar?.name_meetings ?? false }, set: { workspace.setCalendarNames($0) }))
                .disabled(workspace.busy || workspace.calendar?.supported == false)
            Text("Calendar access: \(workspace.calendar?.authorization.replacingOccurrences(of: "_", with: " ") ?? "unavailable")")
            Button("Calendar accounts…") { calendarAccounts = true }
                .accessibilityIdentifier("calendarAccounts")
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
            if !workspace.meeting.isActive && !savedMeeting && (!workspace.transcript.isEmpty || workspace.completedURL != nil) {
                DocumentTitle(workspace: workspace)
                    .padding(.horizontal, 24).padding(.vertical, 10)
            }
            if workspace.displayedText.isEmpty {
                ContentUnavailableView {
                    Label(emptyDocumentTitle, systemImage: "waveform")
                } description: {
                    Text(workspace.meeting.isActive ? "Microphone and system audio are saved locally. Live text appears as it is recognized." : workspace.dictation.isBusy ? "Recognition runs locally. Your transcript appears when recording finishes." : workspace.completedURL != nil ? "No speech was recognized." : "Open a file, paste a link, or record a meeting. Speech is transcribed on this Mac.")
                }
            } else {
                TranscriptReader(
                    initiallyFollowing: workspace.pane == .transcript && (workspace.meeting.isActive || workspace.operation == "Transcribing"),
                    liveMeeting: workspace.pane == .transcript && workspace.meeting.isActive
                ) {
                    if workspace.pane == .transcript && !workspace.meetingParagraphs.isEmpty {
                        LazyVStack(alignment: .leading, spacing: 18) {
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
        if workspace.dictation.isBusy { return workspace.dictation.title }
        if workspace.completedURL != nil { return "No speech recognized" }
        return workspace.operation == nil ? "Drop audio or video" : "Preparing your transcript"
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if workspace.busy { ProgressView().controlSize(.small) }
            Text(workspace.dictation.isBusy ? workspace.dictation.title : workspace.status).font(.callout).foregroundStyle(.secondary)
                .lineLimit(1).accessibilityIdentifier("jobStatus")
            Spacer()
            if workspace.completedURL == nil, workspace.meeting.directory != nil, !workspace.meeting.isActive {
                Button("Transcribe saved audio", action: workspace.retrySavedMeeting)
                    .disabled(workspace.busy)
                    .accessibilityIdentifier("retryMeeting")
            }
            if workspace.completedURL != nil {
                if savedMeeting && !showInputs {
                    NotesAgentMenu(workspace: workspace)
                }
                Button("Create notes", systemImage: "sparkles", action: workspace.generateNotes)
                    .disabled(workspace.busy)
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
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 6) {
                Text(message.components(separatedBy: "\n").first ?? message)
                    .font(.callout).textSelection(.enabled)
                if showSettings {
                    Button("Open Accessibility Settings", action: workspace.paste.showSettings)
                        .accessibilityIdentifier("openPasteSettings")
                }
                if message.contains("\n") {
                    DisclosureGroup("Details") {
                        ScrollView { Text(message).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                            .frame(maxHeight: 160)
                    }
                    .font(.caption)
                }
            }
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel("Dismiss error")
        }
        .padding(12)
        .background(.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("errorMessage")
    }

    private func acceptDrop(_ providers: [NSItemProvider], _ location: CGPoint) -> Bool {
        guard !workspace.busy, let provider = providers.first else { return false }
        // Start loading inside the drop callback, as required by NSItemProvider.
        for type in [UTType.fileURL, .url, .plainText] where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            provider.loadItem(forTypeIdentifier: type.identifier) { item, _ in
                if let source = droppedMediaSource(item, typeIdentifier: type.identifier) {
                    Task { @MainActor in workspace.start(source) }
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
