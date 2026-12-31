import Darwin
import FluidAudio
import Foundation
import SpeakerProtocol

// Anonymous scratch storage disappears even if capture cancels the worker.
// Use positional reads so offline embedding tasks never share a seek cursor.
private final class Samples: AudioSampleSource, @unchecked Sendable {
    private let file: UnsafeMutablePointer<FILE>
    private(set) var sampleCount = 0

    init() throws {
        guard let file = tmpfile() else { throw POSIXError(.EIO) }
        self.file = file
    }

    deinit { fclose(file) }

    // Called serially, only before the immutable offline pass starts.
    func append(_ samples: [Float]) throws {
        let written = samples.withUnsafeBytes { write(fileno(file), $0.baseAddress, $0.count) }
        guard written == samples.count * 4 else { throw POSIXError(.EIO) }
        sampleCount += samples.count
    }

    func copySamples(into destination: UnsafeMutablePointer<Float>, offset: Int, count: Int) throws {
        guard offset >= 0, count >= 0, offset <= sampleCount else { throw POSIXError(.EINVAL) }
        let size = min(count, sampleCount - offset) * 4
        guard pread(fileno(file), destination, size, off_t(offset * 4)) == size else {
            throw POSIXError(.EIO)
        }
    }
}

final class Session {
    private let live = DiarizerManager(config: DiarizerConfig(clusteringThreshold: 0.7045655))
    // Use subsecond labels until three full embedding windows are available.
    private var initial: LSEENDDiarizer?
    private var processed = 0
    private var liveTurns = [SpeakerTurn]()
    private let cache: URL?
    private let audio: Samples
    private var pending = [Float]()
    private var identities = [String: Int]()
    private(set) var turns = [SpeakerTurn]()
    private(set) var confirmed = 0
    private static let rate = AudioTimeline.sampleRate
    private static let block = rate * 10

    init(cache: URL?) async throws {
        self.cache = cache
        audio = try Samples()
        let bootstrap = LSEENDDiarizer()
        let root = cache ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("fast-transcript/speakers")
        try await bootstrap.initialize(variant: .dihard3, stepSize: .step500ms, cacheDirectory: root)
        initial = bootstrap
        let models = try await DiarizerModels.downloadIfNeeded(to: cache)
        live.initialize(models: models)
    }

    private func convert(_ result: DiarizationResult) -> [SpeakerTurn] {
        result.segments.map { segment in
            let index = identities[segment.speakerId] ?? identities.count
            identities[segment.speakerId] = index
            return SpeakerTurn(start: Double(segment.startTimeSeconds),
                               end: Double(segment.endTimeSeconds), index: index)
        }
    }

    func append(_ samples: [Float]) throws {
        try audio.append(samples)
        pending.append(contentsOf: samples)
        if pending.count >= Self.block {
            try flush(Self.block)
        }
        if processed < 3 * Self.block, let initial {
            _ = try initial.process(samples: samples, sourceSampleRate: Double(Self.rate))
            refresh(initial)
        } else {
            initial = nil
            confirmed = processed
            turns = liveTurns
        }
    }

    private func refresh(_ model: LSEENDDiarizer) {
        confirmed = Int(Double(model.timeline.numFinalizedFrames)
            * Double(model.timeline.config.frameDurationSeconds) * Double(Self.rate))
        turns = model.timeline.takeSnapshot().speakers.values.flatMap { person in
            (person.finalizedSegments + person.tentativeSegments).map {
                SpeakerTurn(start: Double($0.startTime), end: Double($0.endTime), index: $0.speakerIndex)
            }
        }
    }

    private func flush(_ count: Int) throws {
        guard count > 0 else { return }
        let result = try live.performCompleteDiarization(
            pending.prefix(count), atTime: Double(processed) / Double(Self.rate))
        processed += count
        pending.removeFirst(count)
        liveTurns += convert(result)
    }

    func finish() async throws -> Bool {
        if let initial {
            _ = try initial.finalizeSession()
            refresh(initial)
            return false
        }
        try flush(pending.count)
        turns = liveTurns
        do {
            let offline = OfflineDiarizerManager(config: OfflineDiarizerConfig())
            let models = try await OfflineDiarizerModels.load(from: cache)
            offline.initialize(models: models)
            let result = try await offline.process(audioSource: audio, audioLoadingSeconds: 0)
            guard !result.segments.isEmpty else { return false }
            identities.removeAll()
            turns = convert(result)
            return true
        } catch {
            FileHandle.standardError.write(Data("Offline speaker refinement unavailable: \(error)\n".utf8))
            return false
        }
    }
}
