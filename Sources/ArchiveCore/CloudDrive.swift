import Foundation

public protocol CloudDrive: Sendable {
    /// Throws unless files saved in `folder` will reach the cloud.
    func checkAvailable(_ folder: URL) throws
    /// Returns once the server has the file.
    func waitUntilUploaded(_ url: URL) async throws
    /// Frees the local copy, and throws unless it is confirmed gone.
    func evict(_ url: URL) async throws
    func download(_ url: URL) async throws
}

/// iCloud Drive and OneDrive. Both report their state through the same macOS file attributes.
public struct SystemCloudDrive: CloudDrive {
    private static let pollInterval = Duration.seconds(1)
    private static let transferTimeout: TimeInterval = 60 * 60
    private static let evictTimeout: TimeInterval = 30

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

    public func waitUntilUploaded(_ url: URL) async throws {
        try await poll(url, for: Self.transferTimeout) { state in
            if let error = state.ubiquitousItemUploadingError { throw ArchiveError.cloud(error.localizedDescription) }
            return state.ubiquitousItemIsUploaded == true && state.ubiquitousItemIsUploading != true
        }
    }

    public func evict(_ url: URL) async throws {
        let provider = CloudProvider.containing(url)
        // Drives can refuse for a moment right after an upload, so keep asking until the copy is gone.
        try await poll(url, for: Self.evictTimeout) { state in
            if state.ubiquitousItemDownloadingStatus == .notDownloaded { return true }
            if case .oneDrive = provider {
                try Self.askOneDriveToFree(url)
            } else {
                try? FileManager.default.evictUbiquitousItem(at: url)
            }
            return false
        }
    }

    public func download(_ url: URL) async throws {
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
        try await poll(url, for: Self.transferTimeout) { state in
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

    private func poll(_ url: URL, for limit: TimeInterval, until done: (URLResourceValues) throws -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(limit)
        while try !done(state(of: url)) {
            guard Date.now < deadline else {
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
