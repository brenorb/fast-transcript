import Foundation
import SwiftParser
import SwiftSyntax

// Use the bound operation as the identity. Ignore layout, translations, comments
// and line numbers. Two controls sharing a handler still need two entries.
func compact(_ node: some SyntaxProtocol) -> String {
    var result = ""
    for token in node.tokens(viewMode: .sourceAccurate) {
        if let previous = result.last, let next = token.text.first,
           (previous.isLetter || previous.isNumber || previous == "}") && next.isLetter {
            result += " "
        }
        result += token.text
    }
    return result
}

final class Actions: SyntaxVisitor {
    let locations: SourceLocationConverter
    var found: [(String, Int)] = []
    init(_ tree: SourceFileSyntax) {
        locations = SourceLocationConverter(fileName: "", tree: tree)
        super.init(viewMode: .sourceAccurate)
    }
    private func record(_ key: String, at node: some SyntaxProtocol) {
        found.append((key, locations.location(for: node.positionAfterSkippingLeadingTrivia).line))
    }

    // Include data-driven menu choices, even when the Button itself is unchanged.
    override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind {
        if node.inheritanceClause?.inheritedTypes.contains(where: { compact($0.type) == "CaseIterable" }) == true {
            for member in node.memberBlock.members {
                guard let cases = member.decl.as(EnumCaseDeclSyntax.self) else { continue }
                for value in cases.elements {
                    record("\(node.name.text).\(value.name.text)", at: value)
                }
            }
        }
        return .visitChildren
    }

    // AppKit also allows installing an action after a control is constructed.
    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        if let first = node.elements.first?.as(MemberAccessExprSyntax.self),
           ["action", "doubleAction"].contains(first.declName.baseName.text),
           node.elements.contains(where: { $0.is(AssignmentExprSyntax.self) }) {
            record(compact(node), at: node)
        }
        return .visitChildren
    }

    private static let controls: Set<String> = [
        "Button", "Toggle", "Picker", "TextField", "SecureField", "TextEditor", "Slider", "Stepper",
        "DatePicker", "ColorPicker", "Link", "ShareLink", "EditButton", "PasteButton", "RenameButton",
        "NSButton", "NSMenuItem", "NSSegmentedControl", "NSPopUpButton", "RegisterEventHotKey",
        "onDrop", "dropDestination", "onSubmit", "onOpenURL", "onTapGesture", "onLongPressGesture",
        "gesture", "simultaneousGesture", "highPriorityGesture", "onKeyPress", "onDelete", "onMove",
        "onDrag", "refreshable", "accessibilityAction", "addButton", "addItem", "setAction",
        "swipeActions", "onPasteCommand", "onExitCommand", "onChange", "onKeyDown", "onHover",
        "addLocalMonitorForEvents", "addGlobalMonitorForEvents", "onContinuousHover"
    ]

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let callee = node.calledExpression
        let member = callee.as(MemberAccessExprSyntax.self)
        var name = member?.declName.baseName.text ?? callee.as(DeclReferenceExprSyntax.self)?.baseName.text ?? ""
        if name == "init", let base = member?.base { name = compact(base).components(separatedBy: ".").last! }
        let args = node.arguments
        let target = args.first { ["action", "primaryAction"].contains($0.label?.text ?? "") }?.expression
        let binding = args.first { ["selection", "isOn", "text", "value", "perform"].contains($0.label?.text ?? "") }
        // MeetingWarning.action is an instruction string, not a callback.
        let warning = name == "MeetingWarning" || (name == "Self" && args.contains(where: { $0.label?.text == "reason" }))
        let callback = target != nil && !warning
        guard Self.controls.contains(name) || name.hasSuffix("Button") || name.hasSuffix("Command")
                || callback
                || node.additionalTrailingClosures.contains(where: { $0.label.text == "primaryAction" })
                || (name == "List" && binding != nil) else { return .visitChildren }

        let handler = target.map(compact) ?? binding.map { compact($0.expression) }
            ?? node.additionalTrailingClosures.first { $0.label.text == "primaryAction" }.map { compact($0.closure) }
            ?? node.trailingClosure.map(compact) ?? compact(args)
        record(handler.isEmpty ? name : "\(name) \(handler)", at: Syntax(member?.declName) ?? Syntax(callee))
        return .visitChildren
    }
}

// These have no command-line effect. Each exception matches one concrete site.
let presentation: [String: [String]] = [
    "Window, sheet and sidebar navigation": [
        "CalendarAccountsView Button {dismiss()}",
        "ContentView onChange {workspace.showingHome=false}",
        "ContentView onChange {workspace.showingHome=false}",
        "ContentView Button {workspace.showingHome=true}",
        "ContentView Button {workspace.section=.transcribe advanced=true workspace.showingHome=true}",
        "ContentView Button {workspace.section=.preferences workspace.showingHome=true}",
        "FastTranscriptApp Button {workspace.showingHome=false NSApp.activate(ignoringOtherApps:true)delegate.showMainWindow(opener:{openWindow(id:\"main\")})}",
        "FastTranscriptApp Button {NSApp.terminate(nil)}",
        "SourceControls Button {expanded.toggle()}",
        "WorkspaceHome HomeSection.meetings",
        "WorkspaceHome HomeSection.transcribe",
        "WorkspaceHome HomeSection.preferences",
        "WorkspaceHome Button {workspace.section=section}",
        "WorkspaceHome Button resume",
        "WorkspaceHome Button {workspace.section=.transcribe advanced=true}",
    ],
    "Switch document pane, find text or scroll the reader": [
        "ContentView onChange {_,visible in workspace.find.available=visible}",
        "ContentView Picker $workspace.pane",
        "SearchableDocument NSMenuItem",
        "SearchableDocument Button {find.perform(.showFindInterface)}",
        "SearchableDocument Button {find.perform(.nextMatch)}",
        "SearchableDocument Button {find.perform(.previousMatch)}",
        "TranscriptReader Control #selector(Control.jump)",
        "TranscriptReader JumpToLiveButton {retainedHeight=measuredSize.height position=TranscriptScrollState(following:true)DispatchQueue.main.async{guard position.following else{return} proxy.scrollTo(bottom,anchor:.bottom)}}",
        "Workspace DocumentPane.transcript",
        "Workspace DocumentPane.notes",
    ],
    "Display, navigate or dismiss diagnostic details": [
        "NoticeBanner Button {showingDetails=true}",
        "NoticeBanner Button dismiss",
        "NoticeBanner onChange {index=0}",
        "NoticeBanner Button {showText(seconds)}",
        "NoticeBanner Button {index=position-1}",
        "NoticeBanner Button {index=position+1}",
    ],
    "Open macOS settings or Finder": [
        "ContentView Button workspace.paste.showSettings",
        "MeetingHistory Button {NSWorkspace.shared.open(workspace.meetingsDirectory)}",
    ],
]

// Existing product gaps only. Remove the exact sites when adding their CLI contracts.
let knownGaps: [String: [String]] = [
    "List or rescan desktop meeting history": [
        "MeetingHistory Button {retry+=1}",
        "MeetingHistory Button {retry+=1}",
        "WorkspaceHome HomeSection.history",
    ],
    "Find the most recent meeting with speech": [
        "FastTranscriptApp Button workspace.openLastMeeting",
        "WorkspaceHome Button workspace.openLastMeeting",
    ],
    "Snooze the five-minute recording reminder": [
        "MeetingSilenceReminder Button {answer(false)}",
    ],
    "Persist an automatic naming agent or turn naming off": [
        "WorkspaceHome Picker $titles.agent",
    ],
    "Persist automatic paste for shortcut dictation": [
        "WorkspaceHome Toggle Binding(get:{workspace.paste.enabled},set:{workspace.paste.setEnabled($0)})",
    ],
]

struct Contract: Decodable {
    let name: String
    let gui: [String]
    let cli: [String]
    let tests: [String]
}

struct Inventory {
    var remaining: [String: Int] = [:]

    init(_ keys: [String]) {
        for key in keys { remaining[key, default: 0] += 1 }
    }

    mutating func consume(_ key: String) -> Bool {
        guard let count = remaining[key] else { return false }
        remaining[key] = count > 1 ? count - 1 : nil
        return true
    }
}

func discover(_ source: String, file: String) -> [(String, Int)] {
    let tree = Parser.parse(source: source)
    guard !tree.hasError else {
        print("\(file): error: could not parse Swift source for GUI/CLI parity")
        exit(1)
    }
    let visitor = Actions(tree)
    visitor.walk(tree)
    return visitor.found
}

// Exercise the scanner on controls that have no entry in the real inventory.
let fixture = #"""
// Button("Ignored", action: ignored)
SwiftUI.Button("Save", action: save)
Button { submit() } label: { Text("Run") }
Toggle("Save", isOn: $enabled)
Picker("Choose", selection: $format) { Text("A") }
Text("Retry").onTapGesture { retry() }
NSButton(title: "Go", target: self, action: #selector(run))
CustomRow(action: workspace.archive)
menu.action = #selector(send)
enum Output: CaseIterable { case pdf, html }
"""#
let detected = discover(fixture, file: "fixture").map { $0.0 }
precondition(detected == ["Button save", "Button {submit()}", "Toggle $enabled", "Picker $format",
    "onTapGesture {retry()}", "NSButton #selector(run)", "CustomRow workspace.archive",
    "menu.action=#selector(send)", "Output.pdf", "Output.html"],
    "unexpected action discovery: \(detected)")
var probe = Inventory(["Button save", "Button removed"])
precondition(probe.consume("Button save"))
precondition(!probe.consume("Button save") && !probe.consume("Button changed"))
precondition(probe.remaining == ["Button removed": 1])

let manifest = "tests/desktop_actions.json"
let contracts = try JSONDecoder().decode([Contract].self, from: Data(contentsOf: URL(fileURLWithPath: manifest)))
let mapped = contracts.flatMap(\.gui)
let local = presentation.values.flatMap { $0 }
let gaps = knownGaps.values.flatMap { $0 }
var inventory = Inventory(mapped + local + gaps)
var failed = false
for contract in contracts where contract.gui.isEmpty || contract.cli.isEmpty || contract.tests.isEmpty {
    print("\(manifest): error: \(contract.name) needs controls, CLI examples and regression tests")
    failed = true
}

let root = "desktop/Sources/FastTranscriptApp"
guard let enumerator = FileManager.default.enumerator(atPath: root) else { exit(1) }
for case let path as String in enumerator where path.hasSuffix(".swift") {
    let file = root + "/" + path
    let source = try String(contentsOfFile: file, encoding: .utf8)
    for (handler, line) in discover(source, file: file) {
        let key = "\(path.dropLast(6)) \(handler)"
        if !inventory.consume(key) {
            print("\(file):\(line): error: unmapped GUI action. Add a CLI contract in \(manifest) for \(key)")
            failed = true
        }
    }
}
for key in inventory.remaining.keys.sorted() {
    print("\(manifest): error: stale GUI mapping or exception: \(key)")
    failed = true
}

let summary = """
## Desktop CLI parity

\(mapped.count) GUI entries mapped to \(contracts.count) operations. \(local.count) presentation entries.
\(gaps.count) entries across \(knownGaps.count) known CLI gaps.

\(knownGaps.keys.sorted().map { "- " + $0 }.joined(separator: "\n"))
"""
print(summary)
if let path = ProcessInfo.processInfo.environment["GITHUB_STEP_SUMMARY"] {
    let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    try handle.seekToEnd()
    var report = summary + "\n\n| GUI operation | fscript examples |\n|---|---|\n"
    for contract in contracts {
        let examples = contract.cli.map { $0.replacingOccurrences(of: "\n", with: " → ") }
        report += "| \(contract.name) | " + examples.map { "`\($0)`" }.joined(separator: "<br>") + " |\n"
    }
    try handle.write(contentsOf: Data(report.utf8))
    try handle.close()
}
if CommandLine.arguments.contains("--strict") && !gaps.isEmpty {
    print("\(manifest): error: strict parity requires closing all known CLI gaps")
    failed = true
}
if failed { exit(1) }
