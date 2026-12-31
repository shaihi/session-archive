import ArchiveCore
import Foundation

/// What the command uses when it is installed without the app. The released app has the same identifier,
/// so the two share settings when both are installed.
enum Release {
    static let version = "1.3.0"
    static let identifier = "io.github.shaihi.session-archive"
}

/// The app this command ships in, if any. Both must use the same settings.
struct HostApp {
    let url: URL
    let identifier: String
    let version: String

    static let current = Bundle.main.executableURL.flatMap(HostApp.init)

    /// `executable` may be a link to Session Archive.app/Contents/Helpers/session-archive.
    init?(executable: URL) {
        let helpers = executable.resolvingSymlinksInPath().deletingLastPathComponent()
        let app = helpers.deletingLastPathComponent().deletingLastPathComponent()
        guard helpers.lastPathComponent == "Helpers", app.pathExtension == "app",
              let info = Bundle(url: app), let identifier = info.bundleIdentifier else { return nil }
        url = app
        self.identifier = identifier
        version = info.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }
}

/// Where everything is, for one run of the command.
struct Workspace: Sendable {
    let paths: ArchivePaths
    let cloud: any CloudDrive
    let location: SaveLocation

    init(paths: ArchivePaths, cloud: any CloudDrive, location: SaveLocation) {
        self.paths = location.folder.map(paths.saving) ?? paths
        self.cloud = cloud
        self.location = location
    }

    static func current() -> Workspace {
        let settings = UserDefaults(suiteName: HostApp.current?.identifier ?? Release.identifier) ?? .standard
        return Workspace(paths: .standard, cloud: SystemCloudDrive(), location: SaveLocation(settings))
    }

    func scan() async throws -> [Session] { try await SessionScanner(paths: paths).scan() }

    @discardableResult
    func choose(_ folder: URL) throws -> URL {
        let folder = folder.standardizedFileURL.resolvingSymlinksInPath()
        let parent = folder.deletingLastPathComponent()
        let exists = try isFolder(folder)
        // Only the last part may be new, so a typing mistake cannot create a whole tree.
        guard try exists || isFolder(parent) else { throw CommandError.missingFolder(parent.path) }
        try cloud.checkAvailable(exists ? folder : parent)
        if !exists { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
        location.choose(folder)
        return folder
    }

    private func isFolder(_ url: URL) throws -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return false }
        guard isDirectory.boolValue else { throw CommandError.notAFolder(url.path) }
        return true
    }
}

enum CommandError: LocalizedError, Equatable {
    case noFolder
    case missingFolder(String)
    case notAFolder(String)
    case shortID(String)
    case unknownID(String)
    case unclearID(String, [String])

    var errorDescription: String? {
        switch self {
        case .noFolder:
            let examples = CloudProvider.available().map { "  session-archive folder '\($0.defaultFolder.path)'" }
            return (["Choose where to save conversations first:"]
                + (examples.isEmpty ? ["  Sign in to iCloud Drive or OneDrive on this Mac, then try again."] : examples)).joined(separator: "\n")
        case .missingFolder(let path): return "There is no folder at \(path)."
        case .notAFolder(let path): return "\(path) is a file, not a folder."
        case .shortID(let id): return "“\(id)” is too short. Use at least \(Array<Session>.shortestID) characters of the ID."
        case .unknownID(let id): return "No conversation has an ID starting with “\(id)”. See: session-archive list"
        case .unclearID(let id, let matches):
            return "“\(id)” matches more than one conversation. Use one of these:\n" + matches.map { "  \($0.plain)" }.joined(separator: "\n")
        }
    }
}

private extension Session {
    /// Starts with the ID, because a project folder starts with a dash and would be read as an option.
    var fullName: String { "\(sessionID)@\(projectFolder)" }
}

extension [Session] {
    static var shortestID: Int { 4 }

    /// Finds one session by the start of its ID, or by "ID@project folder" when the same ID is in two projects.
    func named(_ text: String) throws -> Session {
        if let exact = first(where: { $0.fullName == text }) { return exact }
        guard text.count >= Self.shortestID else { throw CommandError.shortID(text) }
        let matches = filter { $0.sessionID.lowercased().hasPrefix(text.lowercased()) }
        guard let match = matches.first else { throw CommandError.unknownID(text) }
        guard matches.count == 1 else {
            let sameID = Set(matches.map(\.sessionID)).count == 1
            throw CommandError.unclearID(text, matches.map { sameID ? $0.fullName : $0.sessionID }.sorted())
        }
        return match
    }
}
