import AppKit
import Observation

/// The same long-lived app checks permission, owns the clipboard and posts ⌘V.
@MainActor @Observable
final class DictationPaste {
    private static let key = "pasteAfterDictation"
    private let defaults: UserDefaults
    private let hasAccess: () -> Bool
    private let requestAccess: () -> Void
    private let openSettings: () -> Void
    private(set) var enabled: Bool
    var needsAccess = false

    init(defaults: UserDefaults,
         hasAccess: @escaping () -> Bool = { CGPreflightPostEventAccess() },
         requestAccess: @escaping () -> Void = { _ = CGRequestPostEventAccess() },
         openSettings: @escaping () -> Void = {
             if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                 NSWorkspace.shared.open(url)
             }
         }) {
        self.defaults = defaults
        self.hasAccess = hasAccess
        self.requestAccess = requestAccess
        self.openSettings = openSettings
        enabled = defaults.bool(forKey: Self.key)
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: Self.key)
        if value && !hasAccess() { requestAccess() }
        refresh()
        if needsAccess { showSettings() }
    }

    func refresh() { needsAccess = enabled && !hasAccess() }
    func showSettings() { if needsAccess { openSettings() } }

    static func copy(_ text: String, to board: NSPasteboard = .general) -> Int? {
        let compact = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        guard !compact.isEmpty else { return nil }
        board.clearContents()
        return board.setString(compact, forType: .string) ? board.changeCount : nil
    }

    // Revalidate after waiting. Never paste a newer clipboard into an older target.
    func paste(ifUnchanged revision: Int, target: () -> pid_t?,
               board: NSPasteboard = .general,
               modifiers: () -> CGEventFlags = { CGEventSource.flagsState(.combinedSessionState) },
               post: (pid_t) -> Bool = DictationPaste.postCommandV) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(1)
        while !modifiers().intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        guard !Task.isCancelled, enabled else { return false }
        refresh()
        guard !needsAccess, let pid = target(), pid > 0, board.changeCount == revision else { return false }
        return post(pid)
    }

    private nonisolated static func postCommandV(_ pid: pid_t) -> Bool {
        // Allocate the entire chord before sending any part of it.
        let chord: [(CGKeyCode, Bool)] = [(55, true), (9, true), (9, false), (55, false)]
        let events = chord.compactMap { CGEvent(keyboardEventSource: nil, virtualKey: $0.0, keyDown: $0.1) }
        guard events.count == chord.count else { return false }
        for (index, event) in events.enumerated() {
            event.flags = index == events.count - 1 ? [] : .maskCommand
            event.postToPid(pid)
        }
        return true
    }
}
