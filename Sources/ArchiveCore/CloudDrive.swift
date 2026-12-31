import Foundation

public protocol CloudDrive: Sendable {
    /// Throws unless files saved in `folder` will reach the cloud.
    func checkAvailable(_ folder: URL) throws
    /// Returns once the drive says it has the file.
    func waitUntilUploaded(_ url: URL, progress: @Sendable (Double) -> Void) async throws
    /// Frees the local copy, and throws unless it is confirmed gone. `afterUpload` when the server may not have all of it yet.
    func evict(_ url: URL, afterUpload: Bool) async throws
    func download(_ url: URL, progress: @Sendable (Double) -> Void) async throws
}

/// iCloud Drive and OneDrive. Both report their state through the same macOS file attributes.
public struct SystemCloudDrive: CloudDrive {
    private static let pollInterval = Duration.seconds(1)
    /// Counted from the last sign of progress, so a slow transfer can take as long as it needs.
    static let transferLimit: TimeInterval = 60 * 60

    /// OneDrive says "uploaded" as soon as it has taken the file, and frees it only once the server has it.
    static func evictLimit(_ provider: CloudProvider?, afterUpload: Bool) -> TimeInterval {
        if case .oneDrive = provider, afterUpload { return transferLimit }
        return 30
    }

    /// Asking OneDrive starts a program, so ask less often the longer an upload takes.
    static func requestInterval(after waited: TimeInterval) -> TimeInterval { min(waited / 10, 15) }

    private static let keys: Set<URLResourceKey> = [
        .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey,
        .ubiquitousItemDownloadingStatusKey, .ubiquitousItemDownloadingErrorKey,
    ]

    public init() {}

    public func checkAvailable(_ folder: URL) throws {
        guard let provider = CloudProvider.containing(folder) else { throw ArchiveError.notACloudFolder }
        guard CloudProvider.available().contains(provider) else { throw ArchiveError.cloudUnavailable(provider.name) }
        if case .oneDrive = provider { try CloudProvider.startOneDriveIfNeeded() }
    }

    public func waitUntilUploaded(_ url: URL, progress: @Sendable (Double) -> Void) async throws {
        let transfer = CloudProvider.containing(url)?.reportsUploadProgress == true ? TransferProgress(of: url) : nil
        try await poll(url, for: Self.transferLimit, watching: transfer, progress: progress) { state in
            if let error = state.ubiquitousItemUploadingError { throw ArchiveError.cloud(error.localizedDescription) }
            return state.ubiquitousItemIsUploaded == true && state.ubiquitousItemIsUploading != true
        }
    }

    public func evict(_ url: URL, afterUpload: Bool) async throws {
        let provider = CloudProvider.containing(url)
        let started = Date.now
        var nextRequest = started
        // Drives can refuse for a moment right after an upload, so keep asking until the copy is gone.
        try await poll(url, for: Self.evictLimit(provider, afterUpload: afterUpload)) { state in
            if state.ubiquitousItemDownloadingStatus == .notDownloaded { return true }
            if afterUpload, let error = state.ubiquitousItemUploadingError { throw ArchiveError.cloud(error.localizedDescription) }
            guard Date.now >= nextRequest else { return false }
            nextRequest = Date.now.addingTimeInterval(Self.requestInterval(after: Date.now.timeIntervalSince(started)))
            if case .oneDrive = provider {
                try Self.askOneDriveToFree(url)
            } else {
                try? FileManager.default.evictUbiquitousItem(at: url)
            }
            return false
        }
    }

    public func download(_ url: URL, progress: @Sendable (Double) -> Void) async throws {
        let transfer = TransferProgress(of: url)
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
        try await poll(url, for: Self.transferLimit, watching: transfer, progress: progress) { state in
            if let error = state.ubiquitousItemDownloadingError { throw ArchiveError.cloud(error.localizedDescription) }
            return state.ubiquitousItemDownloadingStatus == .current
        }
    }

    /// OneDrive rejects the macOS call and offers this command instead. Its exit code is not
    /// meaningful, so the caller checks the file's actual state.
    private static func askOneDriveToFree(_ url: URL) throws {
        guard let app = CloudProvider.oneDriveApp else { throw ArchiveError.cloudUnavailable("OneDrive") }
        let process = Process()
        process.executableURL = app.appending(path: "Contents/MacOS/OneDrive")
        process.arguments = ["/unpin", url.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let deadline = Date.now.addingTimeInterval(10)
        while process.isRunning && Date.now < deadline { usleep(50_000) }
        if process.isRunning { process.terminate() }
    }

    private func poll(
        _ url: URL, for limit: TimeInterval, watching transfer: TransferProgress? = nil,
        progress: (Double) -> Void = { _ in }, until done: (URLResourceValues) throws -> Bool
    ) async throws {
        var deadline = Deadline(limit: limit, now: .now)
        while try !done(state(of: url)) {
            if let fraction = transfer?.fraction {
                progress(fraction)
                deadline = deadline.extended(by: fraction, now: .now)
            }
            guard Date.now < deadline.end else {
                throw ArchiveError.cloud("it took too long to respond. Check your internet connection and try again.")
            }
            try await Task.sleep(for: Self.pollInterval)
        }
    }

    private func state(of url: URL) throws -> URLResourceValues {
        var fresh = URL(filePath: url.path)
        fresh.removeAllCachedResourceValues()
        return try fresh.resourceValues(forKeys: Self.keys)
    }
}
