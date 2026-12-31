import SwiftUI
import FastTranscriptClient

@MainActor
struct MeetingHeader: View {
    let meeting: MeetingController
    let title: String
    @State private var progress: [UInt64] = []

    private func source(_ key: String, _ fallback: String, _ index: Int) -> String {
        let name = meeting.devices[key] ?? fallback
        guard progress.count == 2 else { return name }
        let seconds = Double(progress[index]) / 16000
        return name + " · " + (seconds == 0 ? "waiting" : timeLabel(seconds))
    }

    var body: some View {
        HStack(spacing: 12) {
            if meeting.state == .recording {
                Image(systemName: "record.circle.fill")
                    .font(.title2).foregroundStyle(.red).accessibilityHidden(true)
            } else {
                ProgressView().controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "Meeting" : title)
                    .font(.headline).lineLimit(1).truncationMode(.middle)
                Text(meeting.status)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityIdentifier("meetingStatus")
                if meeting.state == .recording {
                    HStack(spacing: 12) {
                        Label(source("microphone", "Microphone", 0), systemImage: "mic")
                        Label(source("system", "Mac audio", 1), systemImage: "speaker.wave.2")
                    }.lineLimit(1).truncationMode(.middle).font(.caption.monospacedDigit())
                        .help("Device and last saved audio position. Mac audio can stay idle until sound plays.")
                        .accessibilityIdentifier("savedAudioProgress")
                        .task(id: meeting.directory) {
                            progress = []
                            guard let path = meeting.directory?.appendingPathComponent("meeting.json") else { return }
                            while !Task.isCancelled {
                                let frames = await Task.detached(priority: .utility) {
                                    guard SavedMeeting.regularFile(path), let data = try? Data(contentsOf: path) else { return [UInt64]() }
                                    return (try? JSONDecoder().decode(MeetingManifest.self, from: data))?.track_frames ?? []
                                }.value
                                guard !Task.isCancelled else { return }
                                if frames.count == 2 { progress = frames }
                                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                            }
                        }
                }
            }
            Spacer()
            if meeting.state == .recording, let start = meeting.recordingStartedAt {
                Text(start, style: .timer)
                    .monospacedDigit().fixedSize()
                    .accessibilityLabel("Elapsed recording time")
                    .accessibilityIdentifier("meetingElapsed")
            }
            if meeting.canStop {
                Button("Stop meeting", systemImage: "stop.fill", action: meeting.stop)
                    .buttonStyle(.borderedProminent).tint(.red)
                    .accessibilityIdentifier("stopMeeting")
            } else {
                Button("Cancel", systemImage: "xmark", action: meeting.cancel)
                    .disabled(meeting.state == .cancelling)
                    .accessibilityIdentifier("cancelMeeting")
            }
        }
    }
}
