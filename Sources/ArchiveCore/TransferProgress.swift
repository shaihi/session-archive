import Foundation
import Synchronization

/// How far a cloud drive is with one file: the progress it publishes to Finder and other apps.
final class TransferProgress: Sendable {
    private let latest: Latest
    private nonisolated(unsafe) let subscription: Any

    private final class Latest: Sendable {
        let progress = Mutex<Progress?>(nil)
    }

    init(of file: URL) {
        let latest = Latest()
        self.latest = latest
        subscription = Progress.addSubscriber(forFileURL: file) { progress in
            latest.progress.withLock { $0 = progress }
            return nil
        }
    }

    deinit { Progress.removeSubscriber(subscription) }

    /// Nil until the drive has said something.
    var fraction: Double? { latest.progress.withLock { $0.map { min(max($0.fractionCompleted, 0), 1) } } }
}

/// When to give up on a transfer. Only getting further than before buys more time.
struct Deadline {
    private let limit: TimeInterval
    private let furthest: Double
    let end: Date

    init(limit: TimeInterval, now: Date) { self.init(limit: limit, furthest: 0, end: now.addingTimeInterval(limit)) }

    private init(limit: TimeInterval, furthest: Double, end: Date) {
        self.limit = limit
        self.furthest = furthest
        self.end = end
    }

    func extended(by fraction: Double, now: Date) -> Deadline {
        guard fraction > furthest else { return self }
        return Deadline(limit: limit, furthest: fraction, end: now.addingTimeInterval(limit))
    }
}
