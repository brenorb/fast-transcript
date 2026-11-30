import AppKit
import XCTest
@testable import FastTranscriptApp

@MainActor
final class SingleApplicationTests: XCTestCase {
    func testLeaseExcludesAnotherOwnerAndReleasesWithoutReplacingItsInode() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("app-lease-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var owner = try ApplicationLease.acquire(in: root)
        XCTAssertNotNil(owner)
        let path = root.appendingPathComponent("desktop.lock").path
        let before = try FileManager.default.attributesOfItem(atPath: path)
        XCTAssertEqual((before[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertNil(try ApplicationLease.acquire(in: root))
        owner = nil
        let replacement = try ApplicationLease.acquire(in: root)
        XCTAssertNotNil(replacement)
        let after = try FileManager.default.attributesOfItem(atPath: path)
        XCTAssertEqual(before[.systemFileNumber] as? NSNumber, after[.systemFileNumber] as? NSNumber)
    }

    func testSeparateProcessCannotAcquireTheGuiLeaseUntilOwnerReleases() throws {
        guard let python = ProcessInfo.processInfo.environment["FSCRIPT_DESKTOP_TEST_PYTHON"] else { throw XCTSkip("Run scripts/test_desktop_client.py") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("app-lease-process-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var owner = try ApplicationLease.acquire(in: root)
        XCTAssertNotNil(owner)
        func attempt() throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: python)
            process.arguments = ["-c", "import fcntl,sys\nf=open(sys.argv[1],'a')\ntry: fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)\nexcept BlockingIOError: sys.exit(7)\n", root.appendingPathComponent("desktop.lock").path]
            try process.run(); process.waitUntilExit()
            return process.terminationStatus
        }
        XCTAssertEqual(try attempt(), 7)
        owner = nil
        XCTAssertEqual(try attempt(), 0)
    }

    func testPropertyExistingPeerSelectionIsOrderIndependentAndExcludesCliHelpers() {
        let current = ApplicationPeer(pid: 100, bundleID: ApplicationPeer.bundleID, launched: Date(timeIntervalSince1970: 100))
        let oldest = ApplicationPeer(pid: 1, bundleID: ApplicationPeer.bundleID, launched: Date(timeIntervalSince1970: 10))
        var peers = [oldest,
            ApplicationPeer(pid: 2, bundleID: ApplicationPeer.bundleID + ".cli", launched: Date(timeIntervalSince1970: 0)),
            ApplicationPeer(pid: 3, bundleID: "other.app", launched: Date(timeIntervalSince1970: 0)),
            ApplicationPeer(pid: 4, bundleID: ApplicationPeer.bundleID, launched: Date(timeIntervalSince1970: 200)),
            ApplicationPeer(pid: 5, bundleID: ApplicationPeer.bundleID, launched: Date(timeIntervalSince1970: 50)), current]
        var random: UInt64 = 17
        for _ in 0..<1000 {
            for index in peers.indices {
                random = random &* 6364136223846793005 &+ 1
                peers.swapAt(index, Int(random % UInt64(peers.count)))
            }
            XCTAssertEqual(ApplicationPeer.earlier(than: current, in: peers), oldest)
        }
        XCTAssertNil(ApplicationPeer.earlier(than: current, in: [current, peers.first { $0.pid == 4 }!]))
    }

    func testStartupResolvesAllWaitingScenesBeforeAnyBootstrap() async {
        for primary in [false, true] {
            let startup = ApplicationStartup()
            let first = Task { await startup.wait() }
            let second = Task { await startup.wait() }
            await Task.yield()
            XCTAssertNil(startup.decision)
            startup.resolve(primary)
            let values = await [first.value, second.value]
            XCTAssertEqual(values, [primary, primary])
            startup.resolve(!primary)
            let later = await startup.wait()
            XCTAssertEqual(later, primary)
        }
    }
}
