import SwiftUI
import FastTranscriptIntelligence

enum SettingsSection: String, CaseIterable, Identifiable {
    case transcription = "Transcription", meetings = "Meetings", ai = "AI model"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .transcription: return "waveform"
        case .meetings: return "person.2"
        case .ai: return "sparkles"
        }
    }
}

@MainActor
struct AppSettingsView: View {
    @Bindable var workspace: Workspace
    @State private var calendarAccounts = false

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: Binding<SettingsSection?>(get: { workspace.settingsSection }, set: { if let section = $0 { workspace.settingsSection = section } })) { section in
                Label(section.rawValue, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(180)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fast Transcript").font(.headline)
                    Text("Your words, within reach.").font(.caption).foregroundStyle(.secondary)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(workspace.settingsSection.rawValue).font(.largeTitle.bold())
                    switch workspace.settingsSection {
                    case .transcription: transcription
                    case .meetings: meetings
                    case .ai: ModelSettingsView(assistant: workspace.assistant)
                    }
                    if let error = workspace.error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
                }
                .padding(28)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 780, minHeight: 560)
        .sheet(isPresented: $calendarAccounts) { CalendarAccountsView(workspace: workspace) }
    }

    private var transcription: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Speech recognition runs on this Mac. The speech model is separate from the AI model used for questions.")
                .foregroundStyle(.secondary)
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Speech model", systemImage: "cpu").font(.headline)
                    if let models = workspace.models {
                        Picker("Model", selection: Binding(get: { models.saved_default ?? models.effective_model }, set: { workspace.chooseModel($0) })) {
                            ForEach(models.models) { Text($0.name).tag($0.name) }
                        }
                        if let model = models.models.first(where: { $0.name == models.effective_model }) {
                            Text(model.advice).font(.callout).foregroundStyle(.secondary)
                        }
                        if let override = models.environment_override {
                            Label("Environment override: \(override)", systemImage: "info.circle").font(.caption)
                        }
                        Text("Active: \(models.effective_model). Downloaded on first use when needed.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Reset to default", action: workspace.resetModel)
                    } else { Text("Speech models will appear when the command helper is ready.").foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }.disabled(workspace.busy)
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Dictation", systemImage: "mic").font(.headline)
                    LabeledContent("Global shortcut", value: workspace.dictation.shortcutLabel)
                    Text("Hold the shortcut once dictation is prepared, or use the hold button in the main window.")
                        .font(.callout).foregroundStyle(.secondary)
                    Toggle("Paste automatically", isOn: Binding(get: { workspace.pasteAfterDictation }, set: { workspace.setAutomaticPaste($0) }))
                    Text("Uses Accessibility permission to paste into the original app. Otherwise your words are copied.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let warning = workspace.dictation.shortcutWarning { Text(warning).font(.caption).foregroundStyle(.orange) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }.disabled(workspace.busy)
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Notes agent", systemImage: "doc.text").font(.headline)
                    Picker("External agent", selection: Binding(get: { workspace.agents?.default_agent ?? "auto" }, set: { workspace.chooseAgent($0) })) {
                        Text("Choose automatically").tag("auto")
                        if let agents = workspace.agents {
                            ForEach(agents.agents) { agent in
                                Text(agent.available ? agent.name : "\(agent.name) (not installed)")
                                    .tag(agent.name).disabled(!agent.available)
                            }
                        }
                    }
                    Text("Create notes uses an installed external agent and its own login. Configure transcript questions separately in AI model.")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }.disabled(workspace.busy)
        }
    }

    private var meetings: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Manage recording and meeting names in one place.").foregroundStyle(.secondary)
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Record calls automatically", isOn: Binding(get: { workspace.automaticMeetingsEnabled }, set: { workspace.setAutomaticMeetings($0) }))
                        .disabled(workspace.savingPreference || workspace.loading)
                    Text(workspace.automatic.status).font(.callout).foregroundStyle(.secondary)
                    Divider()
                    Toggle("Use calendar meeting names", isOn: Binding(get: { workspace.calendar?.name_meetings ?? false }, set: { workspace.setCalendarNames($0) }))
                        .disabled(workspace.busy || workspace.calendar?.supported == false)
                    LabeledContent("Calendar access", value: workspace.calendar?.authorization.replacingOccurrences(of: "_", with: " ") ?? "Unavailable")
                        .font(.callout)
                    HStack {
                        Button("Calendar accounts…") { calendarAccounts = true }.accessibilityIdentifier("calendarAccounts")
                        Button("Refresh") { Task { await workspace.refreshCalendar() } }
                    }
                }.padding(12)
            }
            Text("Microphone and system audio are saved locally. Calendar access is requested only when you enable meeting names.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct ModelSettingsView: View {
    @Bindable var assistant: TranscriptAssistant
    @State private var draft = ModelConfiguration()
    @State private var key = ""
    @State private var message: String?
    @State private var failed = false
    @State private var testing = false
    @State private var testTask: Task<Void, Never>?

    init(assistant: TranscriptAssistant) {
        self.assistant = assistant
        _draft = State(initialValue: assistant.configuration)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Ask questions about a transcript with a local model or your own provider. No AI request is sent until you ask a question or test the connection.")
                .foregroundStyle(.secondary)
            GroupBox {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Provider", selection: $draft.provider) {
                        ForEach(ModelProvider.allCases) { Text($0.title).tag($0) }
                    }
                    .onChange(of: draft.provider) { _, provider in
                        draft.baseURL = provider.baseURL; draft.model = provider.model
                        key = ""; message = nil
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("API base URL").font(.headline)
                        TextField("https://your-provider.example/v1", text: $draft.baseURL)
                            .accessibilityIdentifier("modelBaseURL")
                            .onChange(of: draft.baseURL) { _, _ in key = ""; message = nil }
                        Text("Include /v1 when required. Ollama: http://localhost:11434/v1.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Model name").font(.headline)
                        TextField("Exact model ID", text: $draft.model).accessibilityIdentifier("questionModel")
                        Text("Use a chat model available to this provider. For Ollama, pull the model before testing.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(draft.isLocal ? "API key (optional for localhost)" : "API key").font(.headline)
                        SecureField("Stored in macOS Keychain", text: $key).accessibilityIdentifier("modelAPIKey")
                        HStack {
                            Text("Saved per API address in Keychain.").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Load saved key") { loadKey() }.font(.caption)
                        }
                    }
                }.textFieldStyle(.roundedBorder).padding(12)
            }.disabled(testing)
            Label(draft.isLocal ? "Transcript excerpts go to the server on this Mac." : "Transcript excerpts and recent questions go directly to the API address above.",
                  systemImage: draft.isLocal ? "desktopcomputer" : "arrow.up.right.square")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                if testing {
                    ProgressView().controlSize(.small)
                    Button("Cancel test") { testTask?.cancel(); testing = false; message = nil }
                } else {
                    Button("Test connection", action: test).accessibilityIdentifier("testModelConnection")
                }
                Spacer()
                Button("Save settings", action: save)
                    .buttonStyle(.borderedProminent).disabled(testing)
                    .accessibilityIdentifier("saveModelSettings")
            }
            if let message {
                Label(message, systemImage: failed ? "exclamationmark.circle" : "checkmark.circle")
                    .font(.callout).foregroundStyle(failed ? Color.red : Color.secondary)
                    .textSelection(.enabled).accessibilityIdentifier("modelSettingsStatus")
            }
            if assistant.configured {
                Text("Saved model: \(assistant.configuration.model) · \(assistant.configuration.baseURL)")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .onAppear { loadKey() }
        .onChange(of: draft.model) { _, _ in message = nil }
        .onChange(of: key) { _, _ in message = nil }
        .onDisappear { testTask?.cancel(); testing = false }
    }

    private func loadKey() {
        do { key = try assistant.key(for: draft) }
        catch { message = error.localizedDescription; failed = true }
    }
    private func save() {
        do {
            try assistant.save(draft, key: key)
            message = "Settings saved. You can now ask about a transcript."; failed = false
        } catch { message = error.localizedDescription; failed = true }
    }
    private func test() {
        testing = true; message = nil
        let configuration = draft; let apiKey = key
        testTask = Task {
            do {
                try await assistant.test(configuration, key: apiKey)
                guard !Task.isCancelled else { return }
                message = "Connection successful. Save settings to use this model."; failed = false
            } catch {
                guard !Task.isCancelled else { return }
                message = error.localizedDescription; failed = true
            }
            testing = false
        }
    }
}
