import Foundation

/// Keeps the app and the command from moving one conversation at the same time.
/// The system releases the lock when its process ends, so a crash cannot leave a conversation locked.
enum SessionLock {
    static func hold<T>(_ sessionID: String, in paths: ArchivePaths, _ body: () async throws -> T) async throws -> T {
        try FileManager.default.createDirectory(at: paths.locks, withIntermediateDirectories: true)
        let file = open(paths.locks.appending(path: sessionID.lowercased()).path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(file) }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else { throw ArchiveError.alreadyMoving }
        // Closing is not enough: a helper program starting at this moment briefly holds a copy of the open file.
        defer { flock(file, LOCK_UN) }
        return try await body()
    }
}
