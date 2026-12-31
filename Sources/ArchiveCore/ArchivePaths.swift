import Foundation

public struct ArchivePaths: Sendable {
    public static let archiveSuffix = ".tar.zst"

    public let projects: URL        // ~/.claude/projects
    public let liveSessions: URL    // ~/.claude/sessions
    public let cloud: URL           // the folder new archives go to
    public let support: URL         // local manifests, cache, temporary files

    public init(projects: URL, liveSessions: URL, cloud: URL, support: URL) {
        self.projects = projects
        self.liveSessions = liveSessions
        self.cloud = cloud
        self.support = support
    }

    public static var standard: ArchivePaths {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ArchivePaths(
            projects: home.appending(path: ".claude/projects"),
            liveSessions: home.appending(path: ".claude/sessions"),
            cloud: CloudProvider.iCloud.defaultFolder,
            support: home.appending(path: "Library/Application Support/SessionArchive"))
    }

    var manifests: URL { support.appending(path: "manifests") }
    var staging: URL { support.appending(path: "staging") }
    var locks: URL { support.appending(path: "locks") }
    var summaryCache: URL { support.appending(path: "summaries.json") }

    public func transcript(_ id: String, in folder: String) -> URL {
        projects.appending(path: folder).appending(path: "\(id).jsonl")
    }
    public func sideFolder(_ id: String, in folder: String) -> URL {
        projects.appending(path: folder).appending(path: id)
    }
    public func saving(to folder: URL) -> ArchivePaths {
        ArchivePaths(projects: projects, liveSessions: liveSessions, cloud: folder, support: support)
    }

    /// IDs and folder names end up in paths that get deleted, so accept only the expected shapes.
    static func validate(id: String, folder: String) throws {
        guard isSessionID(id) else { throw ArchiveError.invalidSessionID(id) }
        guard !folder.isEmpty, !folder.contains("/"), folder != ".", folder != ".." else {
            throw ArchiveError.invalidSessionID(folder)
        }
    }

    static func isSessionID(_ text: String) -> Bool {
        text.utf8.count == 36 && UUID(uuidString: text) != nil
    }
}

func freeSpace(at url: URL) -> Int64 {
    let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    return values?.volumeAvailableCapacityForImportantUsage ?? .max
}
