import FastTranscriptClient
import Foundation

struct MeetingWarning: Equatable {
    let title: String
    let reason: String
    let action: String
    var seconds: Double?

    private static func source(_ track: String) -> String {
        switch track {
        case "microphone": return "Microphone"
        case "system": return "System audio"
        default: return "Audio"
        }
    }

    private static func cause(_ reason: String?) -> String {
        switch reason?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case nil, "": return "The recorder didn’t report a cause."
        case "default audio device or hardware format changed":
            return "The default audio device or its format changed."
        case let reason?: return reason
        }
    }

    static func live(track: String, reason: String?) -> Self {
        let setting = track == "microphone" ? "Input" : "Output"
        return Self(title: "\(source(track)) connection interrupted", reason: cause(reason),
                    action: "Reconnecting automatically. Check the selected device in System Settings → Sound → \(setting).")
    }

    static func saved(_ manifest: MeetingManifest) -> [Self] {
        guard manifest.hasCoverageChanges else { return [] }
        func seconds(_ frame: UInt64?) -> Double? {
            guard let frame, let rate = manifest.sample_rate, rate > 0 else { return nil }
            return Double(frame) / Double(rate)
        }
        func time(_ frame: UInt64) -> String {
            guard let rate = manifest.sample_rate, rate > 0 else { return "frame \(frame)" }
            let hz = UInt64(rate)
            let whole = frame / hz
            let fraction = (frame % hz) * 1000 / hz
            let hours = whole >= 3600 ? "\(whole / 3600):" : ""
            return hours + String(format: "%02llu:%02llu.%03llu", whole / 60 % 60, whole % 60, fraction)
        }

        var warnings: [Self] = []
        if manifest.state == "interrupted" {
            let ends = zip(["Microphone", "System audio"], manifest.track_frames)
                .map { "\($0) ends at \(time($1))." }.joined(separator: " ")
            warnings.append(Self(title: "Recording ended unexpectedly",
                reason: "\(ends) The recorder didn’t save a stop reason.",
                action: "Check the last words against another recording. Only saved audio can be transcribed.",
                seconds: seconds(manifest.track_frames.min())))
        }
        for event in manifest.route_interruptions ?? [] {
            let track = source(event.track)
            let last = event.last_audio_end_frame
            let detected = event.detected_frame
            let end = event.resume_frame ?? event.resolved_frame
            let location: String
            if let last, let end, end > last {
                location = "\(time(last))–\(time(end))"
            } else if let detected {
                location = "detected at \(time(detected))"
            } else if let last {
                location = "last audio at \(time(last))"
            } else {
                location = "time unavailable"
            }
            let outcome: String
            switch event.resolution {
            case "reconnected": outcome = "\(track) reconnected"
            case "stopped_during_reconnect": outcome = "Recording stopped before \(track.lowercased()) reconnected"
            case "no_post_route_audio": outcome = "No \(track.lowercased()) received after the device change"
            default: outcome = "\(track) interruption · no confirmed restart"
            }
            let action: String
            if let last, let resume = event.resume_frame, resume <= last {
                action = "No gap appears in the saved timing. No action is needed."
            } else {
                action = "Check another recording for missing words. Retrying can’t restore unsaved audio."
            }
            warnings.append(Self(title: "\(outcome) · \(location)", reason: cause(event.reason),
                                 action: action, seconds: seconds(last ?? detected)))
        }
        return warnings
    }
}
