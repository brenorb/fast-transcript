import AppKit
import SwiftUI
import OSLog

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace?
    var openMainWindow: (() -> Void)?
    private var terminating = false
    let startup = ApplicationStartup()
    private var lease: ApplicationLease?
    private var primary: NSRunningApplication?
    private var startupError: Error?
    private var launchFinished = false
    private var forwarding = false
    private var pendingURLs: [URL] = []
    private let logger = Logger(subsystem: "com.brenorb.fast-transcript", category: "lifecycle")

    func applicationWillFinishLaunching(_ notification: Notification) {
        let current = NSRunningApplication.current
        let peers = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.bundleIdentifier == ApplicationPeer.bundleID && $0.processIdentifier != current.processIdentifier
        }
        let candidate = ApplicationPeer(pid: current.processIdentifier, bundleID: ApplicationPeer.bundleID, launched: current.launchDate ?? Date())
        let metadata = peers.map { ApplicationPeer(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier, launched: $0.launchDate ?? .distantPast) }
        if let earlier = ApplicationPeer.earlier(than: candidate, in: metadata) {
            primary = peers.first { $0.processIdentifier == earlier.pid }
            startup.resolve(false)
            return
        }
        do {
            lease = try ApplicationLease.acquire()
            if lease == nil { primary = peers.first }
            startup.resolve(lease != nil)
        } catch {
            startupError = error
            startup.resolve(false)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launchFinished = true
        guard startup.decision == true else {
            reopenPrimary()
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        workspace?.paste.refresh()
    }

    func routeOpenURL(_ url: URL, workspace: Workspace) {
        if startup.decision == true { workspace.open(url) }
        else {
            pendingURLs.append(url)
            if launchFinished { reopenPrimary() }
        }
    }

    func attach(_ workspace: Workspace) {
        self.workspace = workspace
        let urls = pendingURLs
        pendingURLs.removeAll()
        for url in urls { workspace.open(url) }
    }

    private func reopenPrimary() {
        guard !forwarding else { return }
        if primary == nil {
            primary = NSWorkspace.shared.runningApplications.first {
                !$0.isTerminated && $0.bundleIdentifier == ApplicationPeer.bundleID && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
            }
        }
        guard let primary, let bundle = primary.bundleURL else {
            if let startupError {
                let alert = NSAlert(error: startupError)
                alert.messageText = "Fast Transcript could not open its app lock."
                alert.runModal()
            }
            NSApp.terminate(nil)
            return
        }
        forwarding = true
        let urls = pendingURLs
        pendingURLs.removeAll()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        let finished: @Sendable (NSRunningApplication?, Error?) -> Void = { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error { self.logger.error("Reopen existing app: \(error.localizedDescription, privacy: .public)") }
                self.forwarding = false
                if self.pendingURLs.isEmpty { NSApp.terminate(nil) }
                else { self.reopenPrimary() }
            }
        }
        if urls.isEmpty { NSWorkspace.shared.openApplication(at: bundle, configuration: configuration, completionHandler: finished) }
        else { NSWorkspace.shared.open(urls, withApplicationAt: bundle, configuration: configuration, completionHandler: finished) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A visible status-item window is not a visible document. After handling
        // reopen ourselves, suppress AppKit's separate untitled-window fallback.
        !showMainWindow(sender)
    }

    @discardableResult
    func showMainWindow(_ sender: NSApplication = NSApp, opener: (() -> Void)? = nil) -> Bool {
        let documents = sender.windows.filter { $0.canBecomeMain && !($0 is NSPanel) }
        let summary = sender.windows.map { "\(NSStringFromClass(type(of: $0))):visible=\($0.isVisible),main=\($0.canBecomeMain)" }.joined(separator: ";")
        logger.info("Reopen windows: \(summary, privacy: .public)")
        if let visible = documents.first(where: { $0.isVisible && !$0.isMiniaturized }) {
            logger.info("Reopen: front existing document")
            visible.makeKeyAndOrderFront(nil)
        } else if let minimized = documents.first(where: { $0.isMiniaturized }) {
            logger.info("Reopen: restore minimized document")
            minimized.deminiaturize(nil)
            minimized.makeKeyAndOrderFront(nil)
        } else if let open = opener ?? openMainWindow {
            logger.info("Reopen: open registered document")
            open()
        } else {
            logger.info("Reopen: no registered opener")
            return false
        }
        return true
    }

    func mainWindowAppeared() { logger.info("Main document appeared") }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        logger.info("Quit callback; workspace=\(self.workspace != nil)")
        guard let workspace else { return .terminateNow }
        guard !terminating else { return .terminateLater }
        terminating = true
        // Stop capture synchronously before closing-window notifications can
        // turn Quit into a normal finish-and-export request.
        workspace.prepareToQuit()
        workspace.meeting.cancel()
        workspace.dictation.cancel()
        Task {
            await workspace.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        logger.info("App will terminate")
    }
}

@main
@MainActor
struct FastTranscriptApp: App {
    @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var delegate
    @State private var workspace = Workspace()

    var body: some Scene {
        WindowGroup("Fast Transcript", id: "main") {
            WorkspaceWindow(workspace: workspace, delegate: delegate)
        }
        .defaultSize(width: 920, height: 660)
        .windowResizability(.contentMinSize)
        .commands {
            DocumentFindCommands(find: workspace.find)
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…", action: workspace.checkUpdates)
                    .disabled(workspace.checkingUpdates || workspace.loading)
            }
            CommandGroup(replacing: .newItem) {
                Button("Search library…", action: workspace.showLibrary)
                    .keyboardShortcut("k").disabled(workspace.busy)
                Button("Open audio or video…", action: workspace.openFile)
                    .keyboardShortcut("o")
                    .disabled(workspace.busy)
                Button("Paste link and transcribe", action: workspace.pasteLink)
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                    .disabled(workspace.busy)
                Button("Record meeting", action: { workspace.startMeeting() })
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(!workspace.canStartMeeting)
                Button("Open last meeting", action: workspace.openLastMeeting)
                    .disabled(!workspace.canStartMeeting)
                Button("Transcribe saved meeting audio…", action: workspace.openSavedMeeting)
                    .disabled(!workspace.canStartMeeting)
                Divider()
                Button(workspace.dictation.state == .recording || workspace.dictation.state == .starting ? "Finish dictation" : "Start dictation", action: workspace.toggleDictation)
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(workspace.meeting.isActive || workspace.operation != nil || workspace.loading || workspace.savingPreference || !workspace.dictation.canHold || workspace.dictation.state == .preparing)
            }
        }
        MenuBarExtra(isInserted: Binding(
            get: { workspace.hasMeetingIndicator },
            set: { visible in
                if !visible { workspace.removeMeetingIndicator() }
            })) {
            MeetingMenu(workspace: workspace, delegate: delegate)
        } label: {
            Image(nsImage: AppBrand.menuBarImage)
                .renderingMode(.template)
                .accessibilityLabel(workspace.meeting.isActive ? workspace.meeting.indicatorTitle : workspace.automatic.status)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
private struct MeetingMenu: View {
    let workspace: Workspace
    let delegate: ApplicationDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(workspace.meeting.isActive ? workspace.meeting.status : workspace.automatic.status)
        Button("Show transcript") {
            workspace.showingHome = false
            NSApp.activate(ignoringOtherApps: true)
            delegate.showMainWindow(opener: { openWindow(id: "main") })
        }
        if workspace.meeting.canStop { Button("Stop meeting", action: workspace.meeting.stop) }
        if workspace.meeting.isActive {
            Button("Cancel and keep saved audio", action: workspace.meeting.cancel)
                .disabled(workspace.meeting.state == .cancelling)
        }
        Toggle("Record calls automatically", isOn: Binding(get: { workspace.automaticMeetingsEnabled }, set: { workspace.setAutomaticMeetings($0) }))
            .disabled(workspace.savingPreference || workspace.loading)
        Divider()
        Button("Quit Fast Transcript") { NSApp.terminate(nil) }
    }
}

@MainActor
private struct WorkspaceWindow: View {
    let workspace: Workspace
    let delegate: ApplicationDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ContentView(workspace: workspace)
            .task {
                guard await delegate.startup.wait() else { return }
                let action = openWindow
                delegate.openMainWindow = { action(id: "main") }
                delegate.attach(workspace)
                await workspace.bootstrap()
            }
            .onAppear { delegate.mainWindowAppeared() }
            .onOpenURL { delegate.routeOpenURL($0, workspace: workspace) }
    }
}
