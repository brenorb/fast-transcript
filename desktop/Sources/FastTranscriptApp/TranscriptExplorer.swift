import SwiftUI
import FastTranscriptIntelligence

@MainActor
struct TranscriptExplorer<Reader: View>: View {
    @Bindable var workspace: Workspace
    let reader: Reader
    @State private var query = ""
    @State private var selected = 0
    @State private var focusedPassage: Int?
    @State private var showAssistant = true
    @State private var navigation = UUID()
    @FocusState private var searching: Bool

    init(workspace: Workspace, @ViewBuilder reader: () -> Reader) {
        self.workspace = workspace; self.reader = reader()
    }

    private var document: TranscriptDocument { workspace.transcriptDocument }
    private var matches: [TranscriptPassage] { document.search(query) }
    private var hasQuery: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search transcript", text: $query)
                    .textFieldStyle(.plain).focused($searching)
                    .accessibilityIdentifier("transcriptSearch")
                    .onSubmit { move(1) }
                if hasQuery {
                    Text(matches.isEmpty ? "No matches" : "\(min(selected + 1, matches.count)) of \(matches.count) passages")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("transcriptSearchCount")
                    Button { move(-1) } label: { Image(systemName: "chevron.up") }
                        .accessibilityLabel("Previous matching passage").disabled(matches.isEmpty)
                    Button { move(1) } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Next matching passage").disabled(matches.isEmpty)
                    Button { query = ""; focusedPassage = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Clear transcript search")
                } else if focusedPassage != nil {
                    Button("Back to transcript") { focusedPassage = nil }
                }
                Divider().frame(height: 18)
                Button { showAssistant.toggle() } label: { Label("Ask transcript", systemImage: "sparkles") }
                    .accessibilityIdentifier("toggleTranscriptAssistant")
            }
            .buttonStyle(.borderless).padding(.horizontal, 24).padding(.vertical, 12)
            .background(.quaternary.opacity(0.25))
            Divider()
            HSplitView {
                Group {
                    if hasQuery || focusedPassage != nil { passageReader }
                    else { reader }
                }.frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                if showAssistant {
                    TranscriptQuestionsView(workspace: workspace, document: document) { passage in
                        query = ""; focusedPassage = passage.id; navigation = UUID()
                    }
                    .frame(minWidth: 290, idealWidth: 340, maxWidth: 440, maxHeight: .infinity)
                }
            }
        }
        .background {
            Button("Find in transcript") { searching = true }
                .keyboardShortcut("f", modifiers: .command).hidden()
        }
        .onChange(of: query) { _, _ in selected = 0; navigation = UUID() }
    }

    private var passageReader: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if hasQuery && matches.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(hasQuery ? matches : document.passages) { passage in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("[\(passage.reference)] \(passage.label)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Text(highlight(passage)).font(.system(size: 16)).lineSpacing(5).textSelection(.enabled)
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(activeID == passage.id ? Color.accentColor.opacity(0.09) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                            .id(passage.id)
                            .accessibilityIdentifier("transcriptPassage-\(passage.id)")
                        }
                    }.padding(20)
                }
            }
            .onChange(of: activeID) { _, id in if let id { proxy.scrollTo(id, anchor: .top) } }
            .onChange(of: navigation) { _, _ in if let activeID { proxy.scrollTo(activeID, anchor: .top) } }
            .onAppear { if let activeID { proxy.scrollTo(activeID, anchor: .top) } }
        }
    }

    private var activeID: Int? {
        if hasQuery { return matches.indices.contains(selected) ? matches[selected].id : matches.first?.id }
        return focusedPassage
    }
    private func move(_ direction: Int) {
        guard !matches.isEmpty else { return }
        selected = (selected + direction + matches.count) % matches.count
        navigation = UUID()
    }
    private func highlight(_ passage: TranscriptPassage) -> AttributedString {
        var result = AttributedString(passage.text)
        for range in passage.ranges(of: query) {
            if let range = Range(range, in: result) {
                result[range].backgroundColor = Color.yellow.opacity(0.35)
                result[range].foregroundColor = Color.primary
            }
        }
        return result
    }
}

@MainActor
private struct TranscriptQuestionsView: View {
    @Bindable var workspace: Workspace
    let document: TranscriptDocument
    let reveal: (TranscriptPassage) -> Void
    @Environment(\.openSettings) private var openSettings

    private var assistant: TranscriptAssistant { workspace.assistant }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Ask this transcript", systemImage: "sparkles").font(.headline)
                Spacer()
                Button { configure() } label: { Image(systemName: "slider.horizontal.3") }
                    .buttonStyle(.borderless).accessibilityLabel("Configure AI model")
            }.padding(18)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !assistant.configured {
                            VStack(alignment: .leading, spacing: 12) {
                                Image(systemName: "bubble.left.and.text.bubble.right").font(.largeTitle).foregroundStyle(.tint)
                                Text("A conversation with your words").font(.title3.bold())
                                Text("Find decisions, clarify a point, or turn this transcript into next steps.")
                                    .foregroundStyle(.secondary)
                                Button("Choose an AI model", action: configure).buttonStyle(.borderedProminent)
                            }
                        } else if assistant.answers.isEmpty {
                            Text("What would you like to know?").font(.title3.bold())
                            Text("Answers use this transcript and link back to supporting passages.")
                                .font(.callout).foregroundStyle(.secondary)
                            ForEach(["What are the main points?", "What decisions were made?", "What are the next steps?"], id: \.self) { prompt in
                                Button(prompt) { assistant.question = prompt }
                                    .buttonStyle(.bordered).disabled(workspace.busy || assistant.asking)
                            }
                        }
                        ForEach(assistant.answers) { answer in
                            VStack(alignment: .leading, spacing: 12) {
                                Text(answer.question).font(.headline).textSelection(.enabled)
                                // Plain text keeps provider-authored links inert. Sources below are validated IDs.
                                Text(answer.text).font(.callout).lineSpacing(4).textSelection(.enabled)
                                if answer.partial {
                                    Label("Answered from selected excerpts of a long transcript.", systemImage: "doc.text.magnifyingglass")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                if answer.sources.isEmpty {
                                    Text("No verified passage references returned. Check the answer against the transcript.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                ForEach(answer.sources) { passage in
                                    Button { reveal(passage) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Label("[\(passage.reference)] \(passage.label)", systemImage: "arrow.up.left")
                                                .font(.caption.weight(.medium))
                                            Text(passage.text).font(.caption).lineLimit(2).foregroundStyle(.secondary)
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                    }.buttonStyle(.bordered)
                                }
                                Text(answer.model).font(.caption2).foregroundStyle(.tertiary)
                            }.padding(14).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
                        }
                        if assistant.asking {
                            HStack { ProgressView().controlSize(.small); Text("Reading the transcript…").font(.callout) }
                        }
                        if let error = assistant.error {
                            Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
                                .accessibilityIdentifier("transcriptQuestionError")
                        }
                        Color.clear.frame(height: 1).id("answers-bottom")
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: assistant.answers.count) { _, _ in proxy.scrollTo("answers-bottom", anchor: .bottom) }
            }
            Divider()
            composer
        }.background(Color(nsColor: .controlBackgroundColor))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if assistant.configured {
                Text("\(assistant.configuration.model) · \(assistant.configuration.isLocal ? "Local server" : "Cloud API")")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                TextField("Ask about this transcript…", text: Binding(get: { assistant.question }, set: { assistant.question = $0 }), axis: .vertical)
                    .lineLimit(2...5).textFieldStyle(.roundedBorder)
                    .disabled(workspace.busy || assistant.asking)
                    .accessibilityIdentifier("transcriptQuestion")
                Text(assistant.configuration.isLocal ? "Excerpts are sent to your local server." : "Excerpts and recent questions are sent to your configured provider.")
                    .font(.caption2).foregroundStyle(.secondary)
                HStack {
                    Button("Clear conversation", action: assistant.reset).disabled(assistant.answers.isEmpty && !assistant.asking)
                        .buttonStyle(.borderless).font(.caption)
                    Spacer()
                    if assistant.asking { Button("Cancel", action: assistant.cancel) }
                    else {
                        Button("Ask", systemImage: "arrow.up") { assistant.ask(document: document) }
                            .buttonStyle(.borderedProminent)
                            .disabled(workspace.busy || assistant.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("askTranscript")
                    }
                }
                if workspace.busy { Text("Available when transcription finishes.").font(.caption).foregroundStyle(.secondary) }
            }
        }.padding(16)
    }

    private func configure() { workspace.settingsSection = .ai; openSettings() }
}
