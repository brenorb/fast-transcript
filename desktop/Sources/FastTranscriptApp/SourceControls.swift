import SwiftUI

@MainActor
struct SourceActions: View {
    let workspace: Workspace

    var body: some View {
        HStack(spacing: 8) {
            Button("Open file…", systemImage: "folder", action: workspace.openFile)
                .accessibilityIdentifier("openFile")
            Button("Paste link", systemImage: "link", action: workspace.pasteLink)
                .accessibilityIdentifier("pasteLink")
            Button("Record meeting", systemImage: "record.circle", action: { workspace.startMeeting() })
                .accessibilityIdentifier("recordMeeting")
                .disabled(!workspace.canStartMeeting)
                .help("Record microphone and system audio locally. Click Stop when the meeting ends.")
            if workspace.lastMeetingDirectory != nil {
                Button("Open last meeting", systemImage: "clock", action: workspace.openLastMeeting)
                    .disabled(!workspace.canStartMeeting)
                    .accessibilityIdentifier("openLastMeeting")
            }
        }
        .fixedSize()
        .disabled(workspace.busy)
    }
}

@MainActor
struct TranscriptionOptions: View {
    @Bindable var workspace: Workspace
    @Binding var expanded: Bool

    private var selectionTitle: String {
        switch workspace.rangeMode {
        case .all: return "Transcribe part of the recording"
        case .last: return "Selection: last \(workspace.rangeLast)"
        case .interval: return "Selection: \(workspace.rangeStart.isEmpty ? "beginning" : workspace.rangeStart) to \(workspace.rangeEnd.isEmpty ? "end" : workspace.rangeEnd)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Button {
                    expanded.toggle()
                } label: {
                    Label(selectionTitle, systemImage: expanded ? "chevron.down" : "chevron.right")
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("toggleRange")
                Spacer()
                modelMenu
                agentMenu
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
                    Text("Minutes:seconds, or seconds").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                .textFieldStyle(.roundedBorder)
            }
        }
        .font(.callout)
        .disabled(workspace.busy)
    }

    private var modelMenu: some View {
        Menu {
            if let models = workspace.models {
                ForEach(models.models) { model in
                    Button {
                        workspace.chooseModel(model.name)
                    } label: {
                        if model.name == (models.saved_default ?? models.models.first?.name) {
                            Label(model.name, systemImage: "checkmark")
                        } else { Text(model.name) }
                    }
                    .help(model.advice)
                }
                if models.environment_override != nil {
                    Text("An environment override is active")
                }
                Divider()
            }
            Button("Reset model preference", action: workspace.resetModel)
        } label: {
            Label(workspace.models?.effective_model ?? "Model", systemImage: "cpu")
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityIdentifier("modelPicker")
    }

    private var agentMenu: some View {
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
            Button("Choose automatically") { workspace.chooseAgent("auto") }
        } label: {
            Label(workspace.agents?.default_agent ?? "Notes agent", systemImage: "sparkles")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("The selected external agent uses its own login and model provider.")
        .accessibilityIdentifier("agentPicker")
    }
}

@MainActor
struct DictationControls: View {
    let workspace: Workspace

    var body: some View {
        HStack(spacing: 12) {
            HoldToTalkButton(title: workspace.dictation.title,
                enabled: workspace.canDictate,
                shortcutLabel: workspace.shortcutLabel,
                pressed: workspace.holdDictation,
                accessiblePress: workspace.toggleDictation)
                .disabled(!workspace.canDictate)
                .frame(width: 260, height: 30)
            if let label = workspace.shortcutLabel {
                Text("\(label) anywhere").font(.caption).foregroundStyle(.secondary)
            } else if workspace.canDictate {
                Text("Global shortcut unavailable. Use the hold button.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Paste automatically", isOn: Binding(get: { workspace.paste.enabled }, set: { workspace.paste.setEnabled($0) }))
                .toggleStyle(.checkbox).font(.caption)
                .help("After shortcut dictation, paste only when the original app is still active. Requires Accessibility permission. Otherwise the text is copied.")
                .disabled(workspace.busy)
        }
    }
}
