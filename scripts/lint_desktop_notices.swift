import Foundation
import SwiftParser
import SwiftSyntax

// Limit style restrictions to the persistent notice component. Other views
// legitimately use small secondary labels for metadata and keyboard hints.
final class NoticeLint: SyntaxVisitor {
    private let locations: SourceLocationConverter
    private var inBanner = false
    private(set) var findings: [String] = []

    init(file: String, tree: SourceFileSyntax) {
        locations = SourceLocationConverter(fileName: file, tree: tree)
        super.init(viewMode: .sourceAccurate)
    }

    private func report(_ node: some SyntaxProtocol, _ reason: String) {
        let position = locations.location(for: node.positionAfterSkippingLeadingTrivia)
        findings.append("\(position.file):\(position.line):\(position.column): error: \(reason)")
    }

    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
        if node.name.text == "NoticeBanner" {
            inBanner = true
            let identifiers = Set(node.tokens(viewMode: .sourceAccurate).map(\.text))
            if !identifiers.isSuperset(of: ["Button", "dismiss", "accessibilityLabel"]) {
                report(node, "Provide a labeled button to dismiss the notice.")
            }
        }
        return .visitChildren
    }

    override func visitPost(_ node: StructDeclSyntax) {
        if node.name.text == "NoticeBanner" { inBanner = false }
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let name = node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
            ?? node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
        let arguments = node.arguments
        if inBanner {
            let tokens = Set(arguments.tokens(viewMode: .sourceAccurate).map(\.text))
            if name == "font", !tokens.isDisjoint(with: ["caption", "caption2", "footnote"]) {
                report(node, "Use body text or larger in notices.")
            }
            if ["foregroundStyle", "foregroundColor"].contains(name), tokens.contains("secondary") {
                report(node, "Use primary contrast for notice text.")
            }
            if name == "lineLimit", arguments.first?.expression.trimmedDescription == "1" {
                report(node, "Let notice text wrap. Provide Details for long diagnostics.")
            }
        } else if name == "Text" || name == "Label" {
            let direct = arguments.first?.expression.trimmedDescription.lowercased() ?? ""
            let identifiers = arguments.tokens(viewMode: .sourceAccurate).compactMap { token -> String? in
                if case .identifier(let value) = token.tokenKind { return value.lowercased() }
                return nil
            }
            let property = identifiers.contains { $0.hasSuffix("warning") || $0.hasSuffix("error") || $0 == "errormessage" }
            let warningIcon = arguments.contains { $0.label?.text == "systemImage" && $0.expression.trimmedDescription.contains("exclamationmark") }
            if property || warningIcon || direct.contains("may be incomplete") || direct.hasPrefix("\"warning:") {
                report(node, "Present persistent warnings and errors through NoticeBanner with a cause, next step and dismiss action.")
            }
        } else if name == "NoticeBanner" {
            guard let dismiss = arguments.first(where: { $0.label?.text == "dismiss" }),
                  dismiss.expression.as(ClosureExprSyntax.self)?.statements.isEmpty != true else {
                report(node, "Supply a working dismiss action.")
                return .visitChildren
            }
        }
        return .visitChildren
    }
}

func lint(_ source: String, file: String) -> [String] {
    let tree = Parser.parse(source: source)
    guard !tree.hasError else { return ["\(file): error: Could not parse Swift source."] }
    let visitor = NoticeLint(file: file, tree: tree)
    visitor.walk(tree)
    return visitor.findings
}

let banner = "struct NoticeBanner { var body: some View { Button(action: dismiss) { Text(message) }.accessibilityLabel(\"Dismiss\")"
for sample in [
    "Text(workspace.meeting.recognitionWarning)",
    "Label(\"Audio coverage may be incomplete\", systemImage: \"exclamationmark.circle\")",
    "Text(errorMessage)", "NoticeBanner(dismiss: {})",
    banner + ".font(.caption2) } }", banner + ".foregroundStyle(.secondary) } }",
    banner + ".lineLimit(1) } }", "struct NoticeBanner { }"
] {
    precondition(lint(sample, file: "negative fixture").count == 1, sample)
}
precondition(lint("Text(date).font(.caption).foregroundStyle(.secondary)", file: "metadata").isEmpty)
let files = CommandLine.arguments.dropFirst()
guard !files.isEmpty else { exit(2) }
var failures = 0
for file in files {
    for finding in lint(try String(contentsOfFile: file, encoding: .utf8), file: file) {
        print(finding)
        failures += 1
    }
}
if failures != 0 { exit(1) }
print("Desktop notice lint passed for \(files.count) files.")
