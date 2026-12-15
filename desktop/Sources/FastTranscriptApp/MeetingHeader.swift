import SwiftUI

@MainActor
struct MeetingHeader: View {
    let meeting: MeetingController
    let title: String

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
