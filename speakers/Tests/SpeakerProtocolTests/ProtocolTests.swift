import Foundation
import XCTest
@testable import SpeakerProtocol

final class ProtocolTests: XCTestCase {
    func request(_ object: [String: Any]) throws -> AudioRequest {
        try AudioRequest.decode(JSONSerialization.data(withJSONObject: object))
    }

    func testContiguousArrivalsAndTerminalOwnership() throws {
        var timeline = AudioTimeline()
        var seed: UInt64 = 8923
        for _ in 0..<1000 {
            seed = seed &* 6364136223846793005 &+ 1
            let count = Int(seed % 16000) + 1
            let before = timeline.frames
            try timeline.accept(request(["action": "audio", "start_frame": before,
                                         "samples": [Float](repeating: 0.125, count: count)]))
            XCTAssertEqual(timeline.frames, before + count)
            XCTAssertThrowsError(try timeline.accept(request(["action": "audio", "start_frame": before, "samples": [0.1]])))
            XCTAssertEqual(timeline.frames, before + count)
        }
        try timeline.accept(request(["action": "finish"]))
        XCTAssertTrue(timeline.finished)
        XCTAssertThrowsError(try timeline.accept(request(["action": "finish"])))
    }

    func testRejectsInvalidOrUnboundedAudioBeforeChangingTimeline() throws {
        for samples in [[], [1.01], [-1.01], [Double](repeating: 0, count: 16001)] {
            var timeline = AudioTimeline()
            XCTAssertThrowsError(try timeline.accept(request(["action": "audio", "start_frame": 0, "samples": samples])))
            XCTAssertEqual(timeline.frames, 0)
        }
        XCTAssertThrowsError(try request(["action": "finish", "extra": true]))
        var timeline = AudioTimeline()
        XCTAssertThrowsError(try timeline.accept(request(["action": "finish", "samples": []])))
        XCTAssertThrowsError(try timeline.accept(request(["action": "reset"])))
    }

    func testFragmentationIsIndependentOfUTF8AndReadBoundaries() throws {
        let lines = ["{\"action\":\"audio\",\"label\":\"é ✍️\"}", "{\"action\":\"finish\"}"]
        let bytes = Data((lines.joined(separator: "\n") + "\n").utf8)
        for width in 1...bytes.count {
            var decoder = RequestLines()
            var actual: [Data] = []
            for start in stride(from: 0, to: bytes.count, by: width) {
                actual += try decoder.append(bytes[start..<min(start + width, bytes.count)])
            }
            try decoder.finish()
            XCTAssertEqual(actual, lines.map { Data($0.utf8) })
        }
        var decoder = RequestLines()
        _ = try decoder.append(Data("unterminated".utf8))
        XCTAssertThrowsError(try decoder.finish())
        XCTAssertThrowsError(try decoder.append(Data(repeating: 120, count: AudioTimeline.maxLineBytes)))
    }

    func testUpdatesAreBoundedAndNeverClaimSpeechBeyondRealAudio() {
        for seconds in 0...1000 {
            let update = SpeakerUpdate(frames: seconds * 16000, finished: false, turns: [
                SpeakerTurn(start: -1, end: Double(seconds + 5), index: 0),
                SpeakerTurn(start: Double.nan, end: 1, index: 1),
            ])
            XCTAssertEqual(update.replace_from_s, Double(max(0, seconds - 60)))
            for turn in update.turns {
                XCTAssertGreaterThanOrEqual(turn.start_s, update.replace_from_s)
                XCTAssertLessThanOrEqual(turn.end_s, Double(seconds))
                XCTAssertGreaterThan(turn.end_s, turn.start_s)
                XCTAssertEqual(turn.speaker, "Speaker 1")
            }
        }
    }

    func testConfirmationCursorDescribesPredictionsRatherThanReceivedAudio() {
        let update = SpeakerUpdate(frames: 160_000, finished: false, turns: [], confirmedFrames: 96_000)
        XCTAssertEqual(update.processed_frames, 160_000)
        XCTAssertEqual(update.confirmed_frames, 96_000)
        XCTAssertEqual(SpeakerUpdate(frames: 12, finished: false, turns: [], confirmedFrames: 99).confirmed_frames, 12)
        XCTAssertEqual(SpeakerUpdate(frames: 12, finished: false, turns: [], confirmedFrames: -1).confirmed_frames, 0)
        XCTAssertEqual(SpeakerUpdate(frames: 12, finished: true, turns: [], confirmedFrames: 0).confirmed_frames, 12)
    }
}
