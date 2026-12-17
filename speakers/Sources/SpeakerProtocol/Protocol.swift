import Foundation

public enum SpeakerProtocolError: Error, CustomStringConvertible {
    case invalid(String)
    public var description: String {
        switch self { case .invalid(let reason): return reason }
    }
}

/// Private transport. Public meeting policy and text reconciliation live in Rust.
public struct AudioRequest: Decodable {
    public let action: String
    public let start_frame: Int?
    public let samples: [Float]?

    public static func decode(_ data: Data) throws -> AudioRequest {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: ["action", "start_frame", "samples"]) else {
            throw SpeakerProtocolError.invalid("Unsupported speaker request fields")
        }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

public struct AudioTimeline {
    public static let sampleRate = 16_000
    public static let maxLineBytes = 512 * 1024
    public private(set) var frames = 0
    public private(set) var finished = false

    public init() {}

    /// Reject gaps, repeats, invalid samples and unbounded requests before inference.
    public mutating func accept(_ request: AudioRequest) throws {
        guard !finished else { throw SpeakerProtocolError.invalid("Speaker session already finished") }
        switch request.action {
        case "audio":
            guard request.start_frame == frames, let samples = request.samples,
                  !samples.isEmpty, samples.count <= Self.sampleRate,
                  samples.allSatisfy({ $0.isFinite && abs($0) <= 1 }),
                  frames <= Int.max - samples.count else {
                throw SpeakerProtocolError.invalid("Expected contiguous 16 kHz audio of at most one second")
            }
            frames += samples.count
        case "finish":
            guard request.start_frame == nil, request.samples == nil else {
                throw SpeakerProtocolError.invalid("Finish does not accept audio")
            }
            finished = true
        default: throw SpeakerProtocolError.invalid("Expected audio or finish")
        }
    }
}

public struct SpeakerTurn: Codable, Equatable {
    public var start_s: Double
    public var end_s: Double
    public var speaker: String

    public init(start: Double, end: Double, index: Int) {
        start_s = start; end_s = end; speaker = "Speaker \(index + 1)"
    }
}

public struct SpeakerUpdate: Encodable {
    public let version = 1
    public let type: String
    public let processed_frames: Int
    /// Input-rate cursor backed by finalized model predictions, not receipt.
    public let confirmed_frames: Int
    public let replace_from_s: Double
    public let refined: Bool
    public let turns: [SpeakerTurn]

    public init(frames: Int, finished: Bool, turns: [SpeakerTurn], confirmedFrames: Int = 0, refined: Bool = false) {
        self.refined = refined
        type = finished ? "completed" : "update"
        processed_frames = frames
        confirmed_frames = finished ? frames : min(frames, max(0, confirmedFrames))
        let duration = Double(frames) / Double(AudioTimeline.sampleRate)
        let first = finished ? 0 : max(0, duration - 60)
        replace_from_s = first
        self.turns = turns.compactMap { turn in
            guard turn.start_s.isFinite, turn.end_s.isFinite else { return nil }
            var clipped = turn
            clipped.start_s = max(turn.start_s, first)
            clipped.end_s = min(turn.end_s, duration)
            return clipped.end_s > clipped.start_s ? clipped : nil
        }.sorted {
            $0.start_s == $1.start_s ? $0.speaker < $1.speaker : $0.start_s < $1.start_s
        }
    }
}

/// Avoid allocating an arbitrarily large line before validating the request.
public struct RequestLines {
    private var buffer = Data()
    public init() {}
    public mutating func append(_ data: Data) throws -> [Data] {
        var lines: [Data] = []
        for byte in data {
            if byte == 10 {
                lines.append(buffer); buffer.removeAll(keepingCapacity: true)
            } else {
                guard buffer.count < AudioTimeline.maxLineBytes else {
                    throw SpeakerProtocolError.invalid("Speaker request exceeds 512 KiB")
                }
                buffer.append(byte)
            }
        }
        return lines
    }
    public func finish() throws {
        guard buffer.isEmpty else {
            throw SpeakerProtocolError.invalid("Speaker request must end with a newline")
        }
    }
}
