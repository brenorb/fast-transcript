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
        let session = try await Session(cache: cache)
        struct Ready: Encodable {
            let version = 1
            let type = "ready"
            let backend = "FluidAudio WeSpeaker"
            let system_only = true
            let input_sample_rate = AudioTimeline.sampleRate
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
                var refined = false
                if let samples = request.samples {
                    try session.append(samples)
                } else {
                    refined = try await session.finish()
                }
                try emit(SpeakerUpdate(frames: timeline.frames, finished: timeline.finished,
                                       turns: session.turns, confirmedFrames: session.confirmed,
                                       refined: refined))
                if timeline.finished { return }
            }
        }
        try lines.finish()
        throw SpeakerProtocolError.invalid("Speaker input closed before finish")
    }
}
