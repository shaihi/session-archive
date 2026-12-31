import Foundation

/// One file inside a session (the transcript itself or something in its side folder).
public struct FileRecord: Codable, Sendable, Equatable {
    public let path: String      // relative to the project folder
    public let size: Int64
    public let modified: Date
    public let sha256: String    // for symlinks: hash of the link target
}

/// Everything needed to list and restore an archived session without downloading it.
public struct Manifest: Codable, Sendable, Equatable {
    public let sessionID: String
    public let projectFolder: String
    public let summary: TranscriptSummary
    public let files: [FileRecord]
    public let archiveName: String
    public let archiveSize: Int64
    public let archivedAt: Date
    public var root: String      // the cloud folder chosen when this was archived

    public var archiveURL: URL { file(archiveName) }
    var manifestURL: URL { file(manifestName) }
    private func file(_ name: String) -> URL {
        URL(filePath: root).appending(path: projectFolder).appending(path: name)
    }

    public var originalSize: Int64 { files.reduce(0) { $0 + $1.size } }
    public var lastUsed: Date {
        files.first { $0.path == "\(sessionID).jsonl" }?.modified ?? archivedAt
    }
    var key: String { Session.key(sessionID, in: projectFolder) }
    public var manifestName: String {
        archiveName.replacingOccurrences(of: ArchivePaths.archiveSuffix, with: ".json")
    }
}

public struct TranscriptSummary: Codable, Sendable, Equatable {
    public var title: String
    public var firstPrompt: String
    public var workingDirectory: String?

    public init(title: String, firstPrompt: String, workingDirectory: String?) {
        self.title = title
        self.firstPrompt = firstPrompt
        self.workingDirectory = workingDirectory
    }
}

public struct Session: Identifiable, Sendable, Equatable {
    public enum Location: Sendable, Equatable { case local, cloud }

    public let sessionID: String
    public let projectFolder: String
    public let summary: TranscriptSummary
    public let location: Location
    public let size: Int64            // bytes on disk when local
    public let lastUsed: Date
    public let isRunning: Bool
    public let manifest: Manifest?    // present when a cloud copy exists

    /// The same session ID can exist in two project folders with different contents.
    public var id: String { Self.key(sessionID, in: projectFolder) }
    static func key(_ sessionID: String, in folder: String) -> String { "\(folder)/\(sessionID)" }
}

public enum Phase: Sendable, Equatable {
    case waiting, checking, compressing(Double), verifying, uploading(Double?)
    case removing, downloading(Double?), unpacking(Double)

    public var label: String {
        switch self {
        case .waiting: "Waiting its turn"
        case .checking: "Getting ready"
        case .compressing: "Making it smaller"
        case .verifying: "Double-checking the copy"
        case .uploading: "Uploading"
        case .removing: "Freeing up space"
        case .downloading: "Downloading"
        case .unpacking: "Putting it back"
        }
    }

    /// "Uploading 42%", or only the label while nobody knows how far it is.
    public var status: String { fraction.map { "\(label) \(Int($0 * 100))%" } ?? label }

    public var fraction: Double? {
        switch self {
        case .compressing(let value), .unpacking(let value): value
        case .uploading(let value), .downloading(let value): value
        default: nil
        }
    }
}

public enum ArchiveError: LocalizedError, Equatable {
    case invalidSessionID(String)
    case sessionInUse(String)
    case changedDuringArchive
    case verificationFailed(String)
    case alreadyMoving
    case alreadyLocal
    case notOnThisMac
    case missingArchive
    case sideFolderConflict(String)
    case notEnoughSpace(needed: Int64, free: Int64)
    case cloudUnavailable(String)
    case notACloudFolder
    case cloud(String)
    case tool(String)
    case codec(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSessionID: "This conversation has an unexpected name, so it was left alone."
        case .sessionInUse(let why): "This conversation is in use (\(why)). It’s still on your Mac."
        case .changedDuringArchive: "This conversation changed while it was being moved. It’s still on your Mac; try again."
        case .verificationFailed: "The copy didn’t match the original, so nothing was removed. Try again."
        case .alreadyMoving: "This conversation is already being moved. Wait for that to finish."
        case .notOnThisMac: "This conversation is no longer on your Mac. Refresh the list to see where it is."
        case .alreadyLocal: "This conversation is already on your Mac."
        case .missingArchive: "The saved copy can’t be found in your cloud drive. Was it moved or deleted?"
        case .sideFolderConflict(let path): "Other files are in the way at \(path). Move them, then try again."
        case .notEnoughSpace(let needed, let free):
            "Your Mac needs \(needed.formatted(.byteCount(style: .file))) free for this, but has \(free.formatted(.byteCount(style: .file)))."
        case .cloudUnavailable(let name): "\(name) isn’t set up on this Mac. Sign in to it, then try again."
        case .notACloudFolder: "That folder isn’t in iCloud Drive or OneDrive. Choose a folder inside one of them."
        case .cloud(let message): "Your cloud drive reported a problem: \(message)"
        case .tool(let message): "The conversation couldn’t be packed: \(message)"
        case .codec(let message): "The saved copy couldn’t be read: \(message)"
        }
    }
}
