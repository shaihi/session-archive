import AppKit

/// A cloud drive set up on this Mac, and how to tell which one a folder belongs to.
public enum CloudProvider: Hashable, Sendable, Identifiable {
    case iCloud
    case oneDrive(folder: String)     // e.g. "OneDrive-Personal"

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let mobileDocuments = home.appending(path: "Library/Mobile Documents")
    private static let cloudStorage = home.appending(path: "Library/CloudStorage")
    private static let oneDriveBundleIDs = ["com.microsoft.OneDrive", "com.microsoft.OneDrive-mac"]
    static let defaultFolderName = "Claude Session Archive"

    public var id: String { root.path }

    public var name: String {
        switch self {
        case .iCloud: return "iCloud Drive"
        case .oneDrive(let folder):
            let account = folder.dropFirst("OneDrive".count).drop { $0 == "-" || $0 == " " }
            return account.isEmpty || account == "Personal" ? "OneDrive" : "OneDrive (\(account))"
        }
    }

    /// OneDrive publishes 100% as soon as it has taken the file, long before it is uploaded.
    public var reportsUploadProgress: Bool { self == .iCloud }

    public var root: URL {
        switch self {
        case .iCloud: Self.mobileDocuments.appending(path: "com~apple~CloudDocs")
        case .oneDrive(let folder): Self.cloudStorage.appending(path: folder)
        }
    }

    public var defaultFolder: URL { root.appending(path: Self.defaultFolderName) }

    /// Drives that are signed in on this Mac.
    public static func available() -> [CloudProvider] {
        let hasICloud = FileManager.default.ubiquityIdentityToken != nil
            && FileManager.default.fileExists(atPath: CloudProvider.iCloud.root.path)
        let accounts = ((try? FileManager.default.contentsOfDirectory(atPath: cloudStorage.path)) ?? [])
            .filter { $0.hasPrefix("OneDrive") }.sorted()
        return (hasICloud ? [.iCloud] : []) + accounts.map { .oneDrive(folder: $0) }
    }

    /// The drive that syncs `folder`, or nil when it would stay on this Mac only.
    public static func containing(_ folder: URL) -> CloudProvider? {
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        func suffix(under parent: URL) -> ArraySlice<String>? {
            let base = parent.standardizedFileURL.pathComponents
            return path.starts(with: base) ? path.dropFirst(base.count) : nil
        }
        if let rest = suffix(under: cloudStorage) {
            return rest.first.flatMap { $0.hasPrefix("OneDrive") ? .oneDrive(folder: $0) : nil }
        }
        if let rest = suffix(under: mobileDocuments) { return rest.isEmpty ? nil : .iCloud }
        // Desktop and Documents can be synced by iCloud while keeping their normal paths.
        let synced = try? folder.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem
        return synced == true ? .iCloud : nil
    }

    /// "OneDrive › Backups › Claude"
    public func displayPath(of folder: URL) -> String {
        let base = root.standardizedFileURL.pathComponents
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let rest = path.starts(with: base) ? Array(path.dropFirst(base.count)) : Array(path.suffix(1))
        return ([name] + rest).joined(separator: " › ")
    }

    // MARK: OneDrive's app does the syncing, so it has to be running.

    static var oneDriveApp: URL? {
        oneDriveBundleIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    static func startOneDriveIfNeeded() throws {
        let running = oneDriveBundleIDs.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        if running { return }
        guard let app = oneDriveApp else { throw ArchiveError.cloudUnavailable("OneDrive") }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        NSWorkspace.shared.openApplication(at: app, configuration: options)
    }
}
