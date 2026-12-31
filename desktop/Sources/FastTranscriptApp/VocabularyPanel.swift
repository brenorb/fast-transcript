import SwiftUI

@MainActor
struct VocabularyPanel: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var rules: [String: String] = [:]
    @State private var heard = ""
    @State private var spelling = ""
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Personal vocabulary").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
            }
            Text("Correct names and phrases in new recordings, files and dictation. Matches ignore case and respect word boundaries.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let problem {
                NoticeBanner(kind: .error, title: "Vocabulary unavailable", message: problem,
                             guidance: "Check the spelling and settings folder.", dismiss: { self.problem = nil }) {}
            }
            HStack {
                TextField("As transcribed", text: $heard)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                TextField("Preferred spelling", text: $spelling)
                Button(rules[heard.lowercased()] == nil ? "Add" : "Update") { change(["set", "--", heard, spelling]) }
                    .buttonStyle(.borderedProminent)
                    .disabled([heard, spelling].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }.textFieldStyle(.roundedBorder).disabled(working || workspace.busy)
            if rules.isEmpty {
                ContentUnavailableView("No custom spellings", systemImage: "character.book.closed",
                                       description: Text("For example, change “git hub” to “GitHub”."))
            } else {
                List(rules.keys.sorted(), id: \.self) { key in
                    HStack {
                        Text(key).foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                        Text(rules[key] ?? "")
                        Spacer()
                        Button("Remove", systemImage: "minus.circle") { change(["remove", "--", key]) }
                            .buttonStyle(.borderless)
                    }.padding(.vertical, 5)
                }.listStyle(.plain).disabled(working || workspace.busy)
            }
        }.padding(22).frame(width: 540, height: 390)
        .interactiveDismissDisabled(working)
        .task { await load([]) }
    }

    private func change(_ arguments: [String]) {
        guard !working, !workspace.busy else { return }
        working = true
        Task { await load(arguments) }
    }

    private func load(_ arguments: [String]) async {
        working = true
        defer { working = false }
        do {
            let data = try await workspace.vocabulary(arguments)
            rules = try JSONDecoder().decode([String: String].self, from: data)
            if arguments.first == "set" { heard = ""; spelling = "" }
            problem = nil
        } catch { problem = error.localizedDescription }
    }
}
