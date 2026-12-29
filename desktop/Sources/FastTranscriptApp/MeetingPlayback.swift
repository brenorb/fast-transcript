import AVFoundation
import SwiftUI

/// Playback reads only the saved session. The CLI handles channel alignment and mixing.
@MainActor
struct MeetingPlayback: View {
    let workspace: Workspace
    let directory: URL
    @State private var track = "both"
    @State private var speed: Float = 1
    @State private var task: Task<Void, Never>?
    @State private var position: Double?
    @State private var player: AVAudioPlayer?

    var body: some View {
        HStack(spacing: 12) {
            Button(task == nil ? "Play from selection" : "Stop playback",
                   systemImage: task == nil ? "play.fill" : "stop.fill", action: toggle)
                .accessibilityIdentifier("playMeeting")
                .disabled(workspace.busy)
            if let position { Text(timeLabel(position)).monospacedDigit() }
            Spacer()
            Picker("Audio", selection: $track) {
                Text("Both tracks").tag("both")
                Text("Microphone").tag("microphone")
                Text("Mac audio").tag("system")
            }.fixedSize().disabled(task != nil)
            Picker("Speed", selection: $speed) {
                ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) {
                    Text($0.formatted() + "×").tag($0)
                }
            }.fixedSize()
        }
        .onDisappear(perform: stop)
        .onChange(of: workspace.atHome || workspace.busy) { if workspace.atHome || workspace.busy { stop() } }
        .onChange(of: speed) { player?.rate = speed }
    }

    private func stop() {
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        position = nil
    }

    private func toggle() {
        if task != nil { stop(); return }
        let start = workspace.find.selectedTime
        let frames = workspace.meeting.manifest?.track_frames ?? []
        let last = track == "both" ? frames.max() : frames.dropFirst(track == "microphone" ? 0 : 1).first
        let end = last.map { Double($0) / 16000 } ?? workspace.meetingParagraphs.last?.end_s ?? start + 60
        task = Task {
            defer { if !Task.isCancelled { stop() } }
            do {
                var offset = start
                guard offset < end else { throw PlaybackError.noAudio }
                while offset < end && !Task.isCancelled {
                    let wav = try await workspace.meetingAudio(directory, start: offset, track: track)
                    try Task.checkCancellation()
                    let audio = try AVAudioPlayer(data: wav)
                    audio.enableRate = true
                    audio.rate = speed
                    player = audio
                    guard audio.duration > 0, audio.play() else { throw PlaybackError.unavailable }
                    var selected: Double?
                    while audio.isPlaying {
                        try Task.checkCancellation()
                        let time = offset + audio.currentTime
                        position = time
                        if let current = workspace.find.passage(at: time), selected != current {
                            workspace.find.showNearbyText(time)
                            selected = current
                        }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    offset += audio.duration
                    if audio.duration < 60 { break }
                }
            } catch {
                if !Task.isCancelled { workspace.error = error.localizedDescription }
            }
        }
    }
}

private enum PlaybackError: LocalizedError {
    case noAudio, unavailable
    var errorDescription: String? {
        switch self {
        case .noAudio: "This track ends before the selection. Choose an earlier passage or both tracks."
        case .unavailable: "Couldn’t start playback. Check the Mac’s audio output and try again."
        }
    }
}
