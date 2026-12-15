import AppKit
import AVFoundation
import FastTranscriptClient
import Foundation
import Observation
import OSLog

@MainActor @Observable
final class DictationController {
    enum State { case off, preparing, ready, starting, releasedBeforeStart, recording, processing, stopping, failed }
    var state = State.off
    var error: String?
    var shortcutWarning: String?
    var shortcutLabel = "Control-Shift-Space"
    @ObservationIgnored var onRecording: ((Bool) -> Void)?
    @ObservationIgnored var onCompleted: ((RecordingEvent) -> Void)?
    @ObservationIgnored private var environment = CLIProcess.inheritedEnvironment()
    @ObservationIgnored private var executable: URL?
    @ObservationIgnored private var directory: URL?
    @ObservationIgnored private var process: CLIProcess?
    @ObservationIgnored private var task: Task<Void, Never>?
    private enum Trigger { case button, shortcut, toggle }
    private var trigger: Trigger?
    @ObservationIgnored private var intentionalStop = false
    @ObservationIgnored private let hud = DictationHUD()
    @ObservationIgnored private let logger = Logger(subsystem: "com.brenorb.fast-transcript", category: "lifecycle")

    var isBusy: Bool { ![.off, .ready, .failed].contains(state) }
    var isRunning: Bool { task != nil }
    var canHold: Bool { executable != nil && (!isBusy || (trigger != .shortcut && [.starting, .recording].contains(state))) }
    var title: String {
        switch state {
        case .off, .ready: return "Hold to dictate"
        case .preparing: return "Preparing dictation…"
        case .starting: return "Opening microphone…"
        case .recording: return trigger == .toggle ? "Listening · click to finish" : "Listening · release to finish"
        case .releasedBeforeStart, .processing: return "Transcribing dictation…"
        case .stopping: return "Stopping dictation…"
        case .failed: return "Hold to retry dictation"
        }
    }

    func configure(executable: URL, directory: URL, environment: [String: String] = CLIProcess.inheritedEnvironment()) {
        self.environment = environment
        self.executable = executable
        self.directory = directory
    }

    private func begin(_ source: Trigger) {
        guard canHold, !isBusy, trigger == nil else { return }
        trigger = source
        error = nil
        if state == .ready { startClip() }
        else { prepare() }
    }

    private func end(_ source: Trigger) {
        guard trigger == source else { return }
        switch state {
        case .preparing: trigger = nil
        case .starting: state = .releasedBeforeStart
        case .recording: stopClip()
        default: break
        }
    }

    func hold(_ pressed: Bool) {
        if pressed && trigger == .toggle { end(.toggle) }
        else if pressed { begin(.button) }
        else { end(.button) }
    }

    func holdShortcut(_ pressed: Bool) {
        if pressed { begin(.shortcut) }
        else { end(.shortcut) }
    }

    func accessiblePress() {
        if trigger == .toggle { end(.toggle) }
        else if trigger == .button { end(.button) }
        else { begin(.toggle) }
    }

    func releasePhysicalHold() { end(.button) }

    func windowClosed(origin: String) {
        logger.info("Window finish intent; origin=\(origin, privacy: .public), state=\(String(describing: self.state), privacy: .public)")
        if let trigger, trigger != .shortcut { end(trigger) }
    }

    private func prepare() {
        guard let executable, let directory, task == nil else { return }
        state = .preparing
        intentionalStop = false
        task = Task {
            // Authorize only real capture. Explicit WAV fixtures never open a
            // microphone and must not prompt for an unrelated system grant.
            // The backend owns capture and inference. The app owns the shortcut.
            let permitted: Bool
            if environment["FSCRIPT_CAPTURE_TEST_WAV"] != nil {
                permitted = true
            } else {
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .authorized: permitted = true
                case .notDetermined: permitted = await AVCaptureDevice.requestAccess(for: .audio)
                default: permitted = false
                }
            }
            guard !Task.isCancelled else { task = nil; trigger = nil; state = .off; return }
            guard permitted else {
                error = "Allow Fast Transcript in System Settings > Privacy & Security > Microphone, then hold to try again."
                state = .failed; trigger = nil; task = nil; return
            }
            let process = CLIProcess()
            self.process = process
            var decoder = RecordingStreamDecoder()
            var diagnostics = Data()
            var exitStatus: Int32?
            defer { self.process = nil; task = nil; trigger = nil; hud.hide() }
            do {
                for try await event in process.events(executable: executable,
                    arguments: ["record", "--control", "--defer-model", "--output-dir", directory.path, "--quiet"],
                    environment: environment, controlInput: true) {
                    switch event {
                    case .stdout(let bytes):
                        for message in try decoder.append(bytes) {
                            if intentionalStop { continue }
                            switch message.type {
                            case "ready":
                                state = .ready
                                if trigger != nil { startClip() }
                            case "recording":
                                let released = state == .releasedBeforeStart
                                state = .recording
                                error = nil
                                onRecording?(trigger == .shortcut)
                                if released { stopClip() }
                                else if trigger == .shortcut { hud.show("Listening · release to finish", recording: true) }
                                else if trigger == .toggle { hud.show("Listening · ⌘⇧D to finish", recording: true) }
                            case "processing":
                                state = .processing
                                if trigger == .shortcut || trigger == .toggle { hud.show("Transcribing…", recording: false) }
                            case "completed", "cancelled":
                                state = .ready
                                trigger = nil
                                hud.hide()
                                if message.type == "completed" { onCompleted?(message) }
                            case "error":
                                error = message.data.message
                                // A rejected command can leave capture running. Keep its release route.
                                if message.data.fatal == true || state != .recording {
                                    trigger = nil
                                    hud.hide()
                                    state = message.data.fatal == true ? .failed : .ready
                                }
                            default: break
                            }
                        }
                    case .stderr(let bytes):
                        diagnostics.append(bytes)
                        if diagnostics.count > 8192 { diagnostics = Data(diagnostics.suffix(8192)) }
                    case .exited(let code): exitStatus = code
                    }
                }
                if intentionalStop { state = .off; return }
                try decoder.finish(exitStatus: exitStatus ?? 1)
                state = .off
            } catch {
                process.cancel()
                if intentionalStop { state = .off }
                else {
                    let detail = String(decoding: diagnostics, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    self.error = decoder.errorMessage ?? (detail.isEmpty ? error.localizedDescription : detail)
                    state = .failed
                }
            }
        }
    }

    private func send(_ action: String) {
        guard let process else { return }
        Task {
            do { try await process.writeInput(Data("{\"action\":\"\(action)\"}\n".utf8)) }
            catch { if !intentionalStop { self.error = error.localizedDescription; cancel() } }
        }
    }

    private func startClip() { state = .starting; send("start") }
    private func stopClip() {
        state = .processing
        if hud.isVisible { hud.show("Transcribing…", recording: false) }
        send("stop")
    }

    func cancel() {
        logger.info("Dictation cancel; state=\(String(describing: self.state), privacy: .public)")
        trigger = nil
        intentionalStop = true
        hud.hide()
        if process != nil { state = .stopping; process?.cancel() }
        else { task?.cancel(); state = .off }
    }

    func shutdown() async {
        let pending = task
        let hasProcess = process != nil
        cancel()
        // An outstanding OS permission sheet cannot be awaited on Quit.
        if hasProcess { await pending?.value }
    }
}

@MainActor
private final class DictationHUD {
    private var panel: NSPanel?
    private var label: NSTextField?
    private var microphone: NSImageView?
    private var spinner: NSProgressIndicator?
    var isVisible: Bool { panel?.isVisible == true }
    func show(_ text: String, recording: Bool) {
        if panel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 248, height: 42), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let effect = NSVisualEffectView(frame: panel.contentView!.bounds)
            effect.material = .hudWindow
            effect.appearance = NSAppearance(named: .vibrantDark)
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 21
            effect.layer?.masksToBounds = true
            effect.layer?.borderWidth = 0.5
            effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor
            let microphone = NSImageView(frame: NSRect(x: 15, y: 12, width: 18, height: 18))
            microphone.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)
            microphone.contentTintColor = .systemRed
            effect.addSubview(microphone)
            let spinner = NSProgressIndicator(frame: microphone.frame)
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.isDisplayedWhenStopped = false
            effect.addSubview(spinner)
            let label = NSTextField(labelWithString: text)
            label.frame = NSRect(x: 44, y: 12, width: 190, height: 18)
            label.font = .systemFont(ofSize: 13, weight: .medium)
            label.textColor = .white
            effect.addSubview(label)
            panel.contentView = effect
            self.panel = panel; self.label = label
            self.microphone = microphone; self.spinner = spinner
        }
        label?.stringValue = text
        microphone?.isHidden = !recording
        if recording { spinner?.stopAnimation(nil) }
        else { spinner?.startAnimation(nil) }
        if let screen = NSScreen.main {
            panel?.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 124, y: screen.visibleFrame.minY + 28))
        }
        panel?.orderFrontRegardless()
    }
    func hide() { spinner?.stopAnimation(nil); panel?.orderOut(nil) }
}
