import SwiftUI

enum HomeSection: String, CaseIterable {
    case meetings = "Meetings"
    case transcribe = "Transcribe"
    case history = "History"
    case preferences = "Settings"

    var symbol: String {
        switch self {
        case .meetings: "person.2"
        case .transcribe: "doc.badge.plus"
        case .history: "clock"
        case .preferences: "gearshape"
        }
    }
}

struct WorkspaceHome<Settings: View>: View {
    @Bindable var workspace: Workspace
    @Binding var advanced: Bool
    @State private var editingVocabulary = false
    let settings: Settings
    let resume: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(AppBrand.symbol)
                        .font(.system(size: 16))
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    Text("Fast Transcript").font(.headline)
                }
                .padding(.horizontal, 10).padding(.bottom, 20)
                Button("Search library", systemImage: "magnifyingglass", action: workspace.showLibrary)
                    .buttonStyle(.plain).padding(.horizontal, 10).padding(.bottom, 6)
                    .disabled(workspace.busy).help("Search meetings, imports and notes (⌘K)")
                ForEach(HomeSection.allCases, id: \.self) { section in
                    if section == .preferences { Spacer() }
                    Button {
                        workspace.section = section
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.symbol).frame(width: 20).foregroundStyle(.tint)
                            Text(section.rawValue)
                            Spacer()
                        }
                        .padding(10)
                        .background(workspace.section == section ? Color.accentColor.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(workspace.section == section ? .isSelected : [])
                }
                Divider().padding(.vertical, 8)
                DictationControls(workspace: workspace)
                    .padding(.horizontal, 10)
            }
            .padding(.horizontal, 12).padding(.vertical, 22)
            .frame(width: 184)
            .background(.regularMaterial)
            Divider()
            VStack(spacing: 12) {
                if workspace.hasDocument {
                    Button("Return to transcript", systemImage: "arrow.left", action: resume)
                        .buttonStyle(.link).frame(maxWidth: .infinity, alignment: .leading)
                }
                if workspace.section != .transcribe, let range = workspace.rangeSummary {
                    Button("File range · \(range)", systemImage: "scissors") {
                        workspace.section = .transcribe
                        advanced = true
                    }.buttonStyle(.link)
                }
                switch workspace.section {
                case .meetings: meetings
                case .transcribe: files
                case .history: MeetingHistory(workspace: workspace)
                case .preferences: ScrollView { preferences }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    private var meetings: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Meetings").font(.largeTitle.bold())
                Spacer()
                settings
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(0..<41, id: \.self) { i in
                    Capsule().fill(Color.accentColor.opacity(1 - Double(abs(i-20)) / 24))
                        .frame(width: 4, height: 6 + CGFloat(20 - abs(i-20)) * (2 + sin(Double(i) * 1.75)))
                }
            }
            .frame(height: 68).accessibilityHidden(true)
            Text("Record and transcribe").font(.title2.bold())
            Text("Capture your microphone and Mac audio locally.")
                .foregroundStyle(.secondary)
            Button("Record meeting", systemImage: "record.circle") { workspace.startMeeting() }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!workspace.canStartMeeting)
                .accessibilityIdentifier("recordMeeting")
            Spacer()
            Divider()
            HStack {
                Button("Open last meeting", systemImage: "clock", action: workspace.openLastMeeting)
                    .help("Open the most recent completed meeting with recognized speech.")
                    .accessibilityIdentifier("openLastMeeting")
                Spacer()
                Button("Open saved audio…", systemImage: "folder", action: workspace.openSavedMeeting)
                    .help("Transcribe a saved meeting folder.")
            }
            .buttonStyle(.link).disabled(!workspace.canStartMeeting)
        }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Transcribe").font(.largeTitle.bold())
                Spacer()
                Button("File queue", systemImage: "list.bullet") { workspace.showingBatch = true }
            }
            Button(action: workspace.openFile) {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus").font(.largeTitle).foregroundStyle(.tint)
                    Text("Drop audio or video here").font(.headline)
                    Text("Choose files or folders…").foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, minHeight: 105, maxHeight: .infinity)
                .background(Color.accentColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).stroke(.tint.opacity(0.45), style: StrokeStyle(dash: [6, 4])) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("openFile")
            HStack {
                TextField("Media URL or file path", text: $workspace.input)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("mediaInput")
                    .onSubmit { workspace.start() }
                Button("Paste link", systemImage: "link", action: workspace.pasteLink)
                    .accessibilityIdentifier("pasteLink")
                Button("Transcribe") { workspace.start() }
                    .buttonStyle(.borderedProminent).disabled(!workspace.canTranscribe)
                    .accessibilityIdentifier("transcribe")
            }
            TranscriptionOptions(workspace: workspace, expanded: $advanced)
            Divider()
            ModelMenu(workspace: workspace)
        }
        .disabled(workspace.busy)
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Settings").font(.largeTitle.bold())
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") {
                    Task {
                        for setting in Workspace.Setting.allCases { await workspace.refresh(setting) }
                    }
                }
                .disabled(workspace.busy || !workspace.refreshing.isEmpty)
            }
            if !workspace.refreshFailures.isEmpty && !workspace.settingsIssueDismissed {
                let failed = Workspace.Setting.allCases.filter { workspace.refreshFailures[$0] != nil }
                let names = failed.map(\.rawValue).joined(separator: ", ")
                let details = failed.compactMap { workspace.refreshFailures[$0] }.joined(separator: "\n")
                NoticeBanner(kind: .warning, title: "Couldn’t refresh settings",
                             message: "\(names) · Last known values shown where available.\n\(details)",
                             guidance: "Retry to check the current settings.",
                             dismiss: { workspace.settingsIssueDismissed = true }) {
                    Button("Retry") { Task { await workspace.retrySettings() } }
                        .disabled(!workspace.refreshing.isEmpty)
                }
            }
            LabeledContent("Speech model") { ModelMenu(workspace: workspace) }
            LabeledContent("Personal vocabulary") {
                Button("Edit spellings…") { editingVocabulary = true }
                    .sheet(isPresented: $editingVocabulary) { VocabularyPanel(workspace: workspace) }
            }
            LabeledContent("Notes agent") { NotesAgentMenu(workspace: workspace) }
            LabeledContent("Meeting settings") { settings }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                @Bindable var titles = workspace.titles
                Picker("Automatic meeting names", selection: $titles.agent) {
                    Text("Off").tag("")
                    let agents = workspace.agents?.agents ?? []
                    ForEach(agents) { agent in
                        Text(agent.name).tag(agent.name).disabled(!agent.available)
                    }
                    if !workspace.titles.agent.isEmpty && !agents.contains(where: { $0.name == workspace.titles.agent }) {
                        Text("\(workspace.titles.agent) (unavailable)").tag(workspace.titles.agent)
                    }
                }
                .disabled(workspace.busy)
                .accessibilityIdentifier("meetingTitleAgent")
                Text("Choosing an agent shares up to 6,000 transcript characters with its provider after each new meeting without a calendar title. Audio stays on this Mac.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text("Dictation").font(.headline)
            Toggle("Paste automatically", isOn: Binding(get: { workspace.paste.enabled }, set: { workspace.paste.setEnabled($0) }))
                .disabled(workspace.busy)
            Text("Paste into the original app if it still has focus. Otherwise, press ⌘V to paste the copied text.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}
