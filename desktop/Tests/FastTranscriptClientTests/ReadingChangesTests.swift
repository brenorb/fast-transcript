import Foundation
import XCTest
@testable import FastTranscriptClient

final class ReadingChangesTests: XCTestCase {
    private func cue(_ n: Int) -> [String: Any] {
        ["start_s": Double(n), "end_s": Double(n + 1), "text": "Olá é 漢 ✍️ \(n)", "speaker": "Speaker \(n % 3 + 1)"]
    }

    private func changes(_ base: UInt64, _ revision: UInt64, _ edit: [String: Any]) throws -> ReadingChanges {
        try JSONDecoder().decode(ReadingChanges.self, from: JSONSerialization.data(withJSONObject:
            ["version": 1, "base_revision": base, "revision": revision, "segments": edit, "paragraphs": edit]))
    }

    func testRandomEditsReconstructReadingAndPreserveUnchangedRegions() throws {
        var state = ReadingState()
        var expected: [[String: Any]] = []
        var random: UInt64 = 581
        for revision in 1...2000 {
            random = random &* 6364136223846793005 &+ 1
            let start = Int(random % UInt64(expected.count + 1))
            let delete = min(Int((random >> 11) % 4), expected.count - start)
            let insert = (0..<Int((random >> 21) % 4)).map { cue(revision + $0) }
            expected.replaceSubrange(start..<(start + delete), with: insert)
            try state.apply(changes(UInt64(revision - 1), UInt64(revision), ["start": start, "delete": delete, "insert": insert]))
            let decoded = try JSONDecoder().decode([TranscriptSegment].self, from: JSONSerialization.data(withJSONObject: expected))
            XCTAssertEqual(state.view.segments, decoded)
            XCTAssertEqual(state.view.readingParagraphs, decoded)
            XCTAssertEqual(state.view.text, decoded.map(\.text).joined(separator: "\n\n"))
        }
    }

    func testInvalidEditsAreAtomicAndDoNotAdvanceRevision() throws {
        var state = ReadingState()
        try state.apply(changes(0, 1, ["start": 0, "delete": 0, "insert": [cue(0)]]))
        let original = state.view
        let valid = ["start": 1, "delete": 0, "insert": [cue(1)]] as [String: Any]
        for fault in 0..<7 {
            var object: [String: Any] = ["version": 1, "base_revision": 1, "revision": 2, "segments": valid, "paragraphs": valid]
            switch fault {
            case 0: object["base_revision"] = 0
            case 1: object["version"] = 99
            case 2: object["revision"] = 1
            case 3: object["segments"] = ["start": -1, "delete": 0, "insert": []]
            case 4: object["segments"] = ["start": 0, "delete": 2, "insert": []]
            case 5: object["paragraphs"] = ["start": 2, "delete": 0, "insert": []]
            default: object["paragraphs"] = ["start": 1, "delete": 0, "insert": [["start_s": 2, "end_s": 1, "text": "bad"]]]
            }
            let update = try JSONDecoder().decode(ReadingChanges.self, from: JSONSerialization.data(withJSONObject: object))
            XCTAssertThrowsError(try state.apply(update))
            XCTAssertEqual(state.view, original)
            XCTAssertEqual(state.revision, 1)
        }
    }

    func testRealRustMeetingPatchesMatchFullProjectionWithOrWithoutShadowSnapshots() throws {
        try checkRealStream(environmentKey: "FSCRIPT_DESKTOP_TEST_MEETING_EVENTS", mode: .live)
    }

    func testRealRustSavedMeetingPatchesRestoreProgressBeforeCompletion() throws {
        try checkRealStream(environmentKey: "FSCRIPT_DESKTOP_TEST_SAVED_MEETING_EVENTS", mode: .saved)
    }

    private func checkRealStream(environmentKey: String, mode: MeetingStreamDecoder.Mode) throws {
        guard let path = ProcessInfo.processInfo.environment[environmentKey] else {
            throw XCTSkip("Run python3 scripts/test_desktop_client.py for the Rust meeting differential check.")
        }
        let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
        for shadow in [true, false] {
            var transport = Data()
            for line in bytes.split(separator: 10) {
                var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line)) as? [String: Any])
                if !shadow, object["type"] as? String == "update" {
                    var data = try XCTUnwrap(object["data"] as? [String: Any])
                    for field in ["text", "segments", "conversation", "timeline"] { data.removeValue(forKey: field) }
                    object["data"] = data
                }
                transport += try JSONSerialization.data(withJSONObject: object)
                transport.append(10)
            }
            if mode == .live {
                var wrapped = Data()
                var sequence = 0
                func appendWatch(_ type: String, _ data: [String: Any] = [:]) throws {
                    wrapped += try JSONSerialization.data(withJSONObject: ["version": 1, "sequence": sequence, "type": type, "data": data])
                    wrapped.append(10)
                    sequence += 1
                }
                try appendWatch("watch_ready", ["requires_accept": true])
                try appendWatch("accepted", ["episode": 1])
                for line in transport.split(separator: 10) {
                    try appendWatch("meeting", ["episode": 1, "event": JSONSerialization.jsonObject(with: Data(line))])
                }
                try appendWatch("session_exit", ["episode": 1, "status": 0])
                try appendWatch("watch_completed")
                var watcher = MeetingWatchStreamDecoder()
                let automatic = try watcher.append(wrapped)
                try watcher.finish(exitStatus: 0)
                let automaticUpdates = automatic.compactMap { $0.data.event }.filter { $0.type == "update" }
                XCTAssertFalse(automaticUpdates.isEmpty)
                XCTAssertTrue(automaticUpdates.allSatisfy { $0.data.conversation != nil })
            }
            for width in [1, 17, 4096] {
                var decoder = MeetingStreamDecoder(mode: mode)
                var updates = 0
                for offset in stride(from: 0, to: transport.count, by: width) {
                    for event in try decoder.append(transport.subdata(in: offset..<min(offset + width, transport.count))) where event.type == "update" {
                        XCTAssertNotNil(event.data.conversation)
                        updates += 1
                    }
                }
                try decoder.finish(exitStatus: 0)
                XCTAssertGreaterThan(updates, 0)
            }
        }
    }
}
