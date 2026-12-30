import SwiftUI

@MainActor
struct TranscriptionOptions: View {
    @Bindable var workspace: Workspace
    @Binding var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Button {
                    expanded.toggle()
                } label: {
                    Label(workspace.rangeSummary ?? "Transcribe part of the recording", systemImage: expanded ? "chevron.down" : "chevron.right")
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("toggleRange")
                Spacer()
            }
            if expanded {
                HStack {
                    Picker("Selection", selection: $workspace.rangeMode) {
                        ForEach(RangeMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 175)
                    if workspace.rangeMode == .last {
                        TextField("Duration", text: $workspace.rangeLast).frame(width: 90)
                            .accessibilityLabel("Last duration")
                            .accessibilityIdentifier("rangeLast")
                    } else if workspace.rangeMode == .interval {
                        TextField("Start", text: $workspace.rangeStart).frame(width: 90)
                            .accessibilityLabel("Start time")
                            .accessibilityIdentifier("rangeStart")
                        Text("to").foregroundStyle(.secondary)
                        TextField("End", text: $workspace.rangeEnd).frame(width: 90)
                            .accessibilityLabel("End time")
                            .accessibilityIdentifier("rangeEnd")
                    }

                    Spacer()
                }
                .textFieldStyle(.roundedBorder)
                Text("Minutes:seconds, or seconds").font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .disabled(workspace.busy)
    }

}

struct ModelMenu: View {
    let workspace: Workspace

    var body: some View {
        Menu {
            if let models = workspace.models {
                ForEach(ModelCatalog.Group.allCases, id: \.self) { group in
                    let choices = models.models.filter { $0.group == group }
                    if !choices.isEmpty {
                        Section(group.rawValue) {
                            ForEach(choices) { model in
                                Button {
                                    workspace.chooseModel(model.name)
                                } label: {
                                    if model.name == models.effective_model {
                                        Label(model.menuLabel, systemImage: "checkmark")
                                    } else if group == .download {
                                        Label(model.menuLabel, systemImage: "arrow.down.circle")
                                    } else { Text(model.menuLabel) }
                                }
                                .help(model.advice)
                                .disabled(group == .unavailable)
                            }
                        }
                    }
                }
                if models.environment_override != nil {
                    Text("An environment override is active")
                }
                Divider()
            }
            Button("Reset model preference", action: workspace.resetModel)
        } label: {
            Label(workspace.models?.active?.label ?? workspace.models?.effective_model ?? "Model", systemImage: "cpu")
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityIdentifier("modelPicker")
        .disabled(workspace.busy)
    }
}

@MainActor
struct NotesAgentMenu: View {
    let workspace: Workspace

    var body: some View {
        Menu {
            if let agents = workspace.agents {
                ForEach(agents.agents) { agent in
                    Button {
                        workspace.chooseAgent(agent.name)
                    } label: {
                        if agent.name == agents.default_agent { Label(agent.name, systemImage: "checkmark") }
                        else { Text(agent.name) }
                    }
                    .disabled(!agent.available)
                }
            }
            if workspace.refreshFailures[.agents] != nil {
                Button("Agent list unavailable · Retry") { Task { await workspace.refreshAgents() } }
            }
            Button("Choose automatically") { workspace.chooseAgent("auto") }
        } label: {
            Label(workspace.agents?.default_agent ?? "Notes agent", systemImage: "sparkles")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("The selected external agent uses its own login and model provider.")
        .accessibilityIdentifier("agentPicker")
        .disabled(workspace.busy || workspace.refreshing.contains(.agents))
    }
}

@MainActor
struct DictationControls: View {
    static func hint(_ shortcut: String?) -> String {
        shortcut.map { "Hold \($0) to dictate anywhere" }
            ?? "Global shortcut unavailable. Use File → Start dictation (⌘⇧D)."
    }

    let workspace: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Dictation", systemImage: "mic").font(.headline)
            if let shortcut = workspace.shortcutLabel {
                HStack(spacing: 4) {
                    Text("Hold").foregroundStyle(.secondary)
                    ForEach(shortcut.components(separatedBy: "-"), id: \.self) { key in
                        Text(key == "Control" ? "⌃" : key == "Shift" ? "⇧" : key)
                            .padding(.horizontal, 5).padding(.vertical, 3)
                            .background(.background, in: RoundedRectangle(cornerRadius: 4))
                    }
                }.font(.callout).accessibilityElement(children: .ignore).accessibilityLabel(Self.hint(shortcut))
            } else if workspace.shortcutAttempted {
                Text(Self.hint(nil)).font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Retry shortcut", action: workspace.registerDictationShortcut)
                    .accessibilityIdentifier("retryShortcut")
            } else {
                Text("Setting up shortcut…")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dictationShortcut")
    }
}
