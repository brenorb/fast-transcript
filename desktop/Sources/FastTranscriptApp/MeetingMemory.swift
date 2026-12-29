import SwiftUI

struct MeetingEvidence: Decodable {
    struct Passage: Decodable, Identifiable {
        let id: Int
        let title, path, text: String
        let speaker: String?
        let seconds: Double
    }
    struct Claim: Decodable {
        let source: Int
        let answer, quote: String
    }
    let sources: [Passage]
    let claims: [Claim]
    let preview: String
    let unreadable: [String]
}

@MainActor
struct MeetingMemory: View {
    let workspace: Workspace
    let question: String
    let closeLibrary: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var result: MeetingEvidence?
    @State private var problem: String?
    @State private var sending = false
    @State private var answeredBy: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ask meetings").font(.title2.bold())
                Spacer()
                Button("Back") { dismiss() }.keyboardShortcut(.cancelAction).disabled(sending)
            }
            Text(question).font(.headline).lineLimit(3).textSelection(.enabled)
            if let problem {
                NoticeBanner(kind: .error, title: "Couldn’t answer", message: problem,
                             guidance: "Go back to preview the latest passages or try another agent.",
                             dismiss: { self.problem = nil }) {}
            }
            if let result {
                if !result.unreadable.isEmpty {
                    Text("\(result.unreadable.count) meetings could not be read.").foregroundStyle(.secondary)
                }
                if result.sources.isEmpty {
                    ContentUnavailableView("No matching passages", systemImage: "text.magnifyingglass",
                                           description: Text("Try a project name or speaker from a completed meeting."))
                } else {
                    if let answeredBy {
                        Text(result.claims.isEmpty ? "Insufficient evidence" : "Answer from \(answeredBy) · Check the quotes below")
                            .font(.headline)
                    } else {
                        Text("Only your question and the numbered excerpts, with speakers and times, go to the agent. Its provider may process them online. Meeting titles stay here.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(result.claims.indices, id: \.self) { i in
                                let claim = result.claims[i]
                                Text(claim.answer).font(.headline)
                                Text("[\(claim.source)] “\(claim.quote)”").foregroundStyle(.secondary)
                            }
                            ForEach(result.sources) { source in
                                Divider()
                                Button { open(source) } label: {
                                    Text("[\(source.id)] \(source.title) · \(timeLabel(source.seconds)) · \(source.speaker ?? "Unknown")")
                                }.buttonStyle(.link).disabled(workspace.busy || sending)
                                Text(source.text).fixedSize(horizontal: false, vertical: true)
                            }
                        }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    let agents = workspace.agents?.agents.filter(\.available) ?? []
                    HStack {
                        if sending { ProgressView().controlSize(.small) }
                        else if agents.isEmpty { Text("Connect an agent in Settings to ask a question.").foregroundStyle(.secondary) }
                        Spacer()
                        Menu("Send to agent…") {
                            ForEach(agents) { agent in
                                Button(agent.name) { send(agent.name, preview: result.preview) }
                            }
                        }.fixedSize().disabled(sending || agents.isEmpty)
                    }
                }
            } else if problem == nil { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            Spacer(minLength: 0)
        }.padding(22).frame(width: 610, height: 490)
        .interactiveDismissDisabled(sending)
        .task {
            await load([])
            if workspace.agents == nil { await workspace.refreshAgents() }
        }
    }

    private func open(_ passage: MeetingEvidence.Passage) {
        dismiss()
        closeLibrary()
        workspace.openDocument(URL(fileURLWithPath: passage.path), title: passage.title, isMeeting: true, seconds: passage.seconds)
    }

    private func send(_ name: String, preview: String) {
        sending = true
        Task {
            defer { sending = false }
            await load(["--agent", name, "--expect", preview])
            if problem == nil { answeredBy = name }
        }
    }

    private func load(_ options: [String]) async {
        problem = nil
        do {
            let data = try await workspace.libraryOutput(["ask", "--root", workspace.libraryRoot.path] + options + ["--", question])
            result = try JSONDecoder().decode(MeetingEvidence.self, from: data)
        } catch { problem = error.localizedDescription }
    }
}
