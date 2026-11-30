import AppKit
import Darwin

/// A GUI-only lease. CLI jobs retain their existing independent ownership.
final class ApplicationLease {
    private let descriptor: Int32

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("fast-transcript", isDirectory: true)
    }

    static func acquire(in directory: URL = ApplicationLease.directory) throws -> ApplicationLease? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("desktop.lock").path
        let descriptor = Darwin.open(path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let reason = errno
            Darwin.close(descriptor)
            if reason == EWOULDBLOCK { return nil }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(reason))
        }
        return ApplicationLease(descriptor: descriptor)
    }

    private init(descriptor: Int32) { self.descriptor = descriptor }
    deinit {
        flock(descriptor, LOCK_UN)
        Darwin.close(descriptor)
        // Never unlink a lock inode that a concurrent launch could already use.
    }
}

struct ApplicationPeer: Equatable {
    let pid: Int32
    let bundleID: String?
    let launched: Date

    static let bundleID = "com.brenorb.fast-transcript"

    static func earlier(than current: ApplicationPeer, in peers: [ApplicationPeer]) -> ApplicationPeer? {
        peers.filter { $0.bundleID == bundleID && $0.pid != current.pid && precedes($0, current) }
            .min(by: precedes)
    }

    private static func precedes(_ a: ApplicationPeer, _ b: ApplicationPeer) -> Bool {
        a.launched == b.launched ? a.pid < b.pid : a.launched < b.launched
    }
}

/// Scene tasks cannot bootstrap helpers until launch ownership is resolved.
@MainActor
final class ApplicationStartup {
    private(set) var decision: Bool?
    private var waiters: [CheckedContinuation<Bool, Never>] = []

    func resolve(_ primary: Bool) {
        guard decision == nil else { return }
        decision = primary
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume(returning: primary) }
    }

    func wait() async -> Bool {
        if let decision { return decision }
        return await withCheckedContinuation { waiters.append($0) }
    }
}
