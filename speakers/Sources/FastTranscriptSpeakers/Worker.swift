import Foundation
import Darwin
import FluidAudio
import SpeakerProtocol

/// An owned implementation detail of fscript, never an additional user command.
@main struct SpeakerWorker {
    static func emit<T: Encodable>(_ value: T) throws {
        var data = try JSONEncoder().encode(value)
        data.append(10)
        try FileHandle.standardOutput.write(contentsOf: data)
    }

    static func main() async {
        if CommandLine.arguments.dropFirst().elementsEqual(["--version"]) {
            print("FastTranscriptSpeakers protocol 1")
            return
        }
        do { try await run() }
        catch {
            try? FileHandle.standardError.write(contentsOf: Data("Speaker worker: \(error)\n".utf8))
            exit(1)
        }
    }

    static func run() async throws {
        guard CommandLine.arguments.count == 1 else {
            throw SpeakerProtocolError.invalid("This is a private fscript worker")
        }
        let environment = ProcessInfo.processInfo.environment
        let cache = environment["FSCRIPT_MEETING_SPEAKERS_MODEL_DIR"].map(URL.init(fileURLWithPath:))
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("fast-transcript/speakers")
        let diarizer = LSEENDDiarizer()
        try await diarizer.initialize(variant: .dihard3, stepSize: .step500ms, cacheDirectory: cache)
        struct Ready: Encodable {
            let version = 1
            let type = "ready"
            let backend = "FluidAudio LS-EEND DIHARD III, 500ms"
            let input_sample_rate = AudioTimeline.sampleRate
            let max_speakers = 10
        }
        try emit(Ready())
        var timeline = AudioTimeline()
        var lines = RequestLines()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            // Foundation read(upToCount:) can wait to fill a pipe read, leaving
            // a short final JSONL fragment waiting for the next request forever.
            let count = Darwin.read(STDIN_FILENO, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            if count == 0 { break }
            let bytes = Data(buffer.prefix(count))
            for line in try lines.append(bytes) {
                let request = try AudioRequest.decode(line)
                try timeline.accept(request)
                if let samples = request.samples {
                    // LS-EEND's native rate is 8 kHz. The transport is 16 kHz.
                    _ = try diarizer.process(samples: samples, sourceSampleRate: Double(AudioTimeline.sampleRate))
                } else {
                    _ = try diarizer.finalizeSession()
                }
                let speakers = diarizer.timeline.takeSnapshot().speakers
                let turns = speakers.values.flatMap { person in
                    (person.finalizedSegments + person.tentativeSegments).map {
                        SpeakerTurn(start: Double($0.startTime), end: Double($0.endTime), index: $0.speakerIndex)
                    }
                }
                let confirmedFrames = Int((Double(diarizer.timeline.numFinalizedFrames)
                    * Double(diarizer.timeline.config.frameDurationSeconds)
                    * Double(AudioTimeline.sampleRate)).rounded(.down))
                try emit(SpeakerUpdate(frames: timeline.frames, finished: timeline.finished,
                                       turns: turns, confirmedFrames: confirmedFrames))
                if timeline.finished { return }
            }
        }
        try lines.finish()
        throw SpeakerProtocolError.invalid("Speaker input closed before finish")
    }
}
