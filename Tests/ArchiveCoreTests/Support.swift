import Foundation
@testable import ArchiveCore
@testable import SessionArchive

/// Records calls and can be told to fail, standing in for iCloud.
final class FakeCloud: CloudDrive, @unchecked Sendable {
    var available = true
    var uploadError: Error?
    var evictError: Error?
    var stall = false
    var onUpload: (() throws -> Void)?
    var steps: [Double] = []
    private(set) var evicted: [String] = []
    private(set) var evictedAfterUpload: [Bool] = []

    func checkAvailable(_ folder: URL) throws { if !available { throw ArchiveError.cloudUnavailable("Test") } }
    func waitUntilUploaded(_ url: URL, progress: @Sendable (Double) -> Void) async throws {
        steps.forEach(progress)
        if let uploadError { throw uploadError }
        while stall { try await Task.sleep(for: .milliseconds(50)) }
        try onUpload?()
    }
    func evict(_ url: URL, afterUpload: Bool) async throws {
        evictedAfterUpload.append(afterUpload)
        if let evictError { throw evictError }
        evicted.append(url.lastPathComponent)
    }
    func download(_ url: URL, progress: @Sendable (Double) -> Void) async throws { steps.forEach(progress) }
}

/// Settings that never reach the real preferences folder.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

struct Sandbox {
    static let folder = "-Users-me-Projects-demo"
    let root: URL
    let paths: ArchivePaths
    let cloud = FakeCloud()
    let defaults = MemoryDefaults()

    init(root: URL = FileManager.default.temporaryDirectory.appending(path: "archive-tests-\(UUID().uuidString)")) throws {
        self.root = root
        paths = ArchivePaths(projects: root.appending(path: "projects"), liveSessions: root.appending(path: "sessions"),
                             cloud: root.appending(path: "cloud"), support: root.appending(path: "support"))
        for url in [paths.projects.appending(path: Self.folder), paths.liveSessions] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// A model whose cloud folder is already chosen, unless told otherwise.
    @MainActor func model(located: Bool = true) -> AppModel {
        if located { defaults.set(paths.cloud.path, forKey: "cloudFolder") }
        return AppModel(paths: paths, cloud: cloud, defaults: defaults)
    }

    var archiver: Archiver { Archiver(paths: paths, cloud: cloud) }

    @discardableResult
    func addSession(id: String = UUID().uuidString.lowercased(), age: TimeInterval = 3600, sideFiles: Bool = true, folder: String = Sandbox.folder,
                    title: String = "Trip film plan", prompt: String = "Plan the trip film", bytes: Int = 200_000) throws -> String {
        var random = Data(count: bytes)
        random.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, bytes) }
        let image = random.base64EncodedString()
        let lines = [
            #"{"type":"user","cwd":"/Users/me/Projects/demo","message":{"content":"\#(prompt)"}}"#,
            #"{"type":"assistant","data":"\#(image)"}"#, #"{"type":"assistant","data":"\#(image)"}"#,
            #"{"type":"ai-title","aiTitle":"\#(title)"}"#,
        ]
        let transcript = paths.transcript(id, in: folder)
        try FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(lines.joined(separator: "\n").utf8).write(to: transcript)
        if sideFiles {
            let tools = paths.sideFolder(id, in: folder).appending(path: "tool-results")
            try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
            try Data("result".utf8).write(to: tools.appending(path: "a.txt"))
            try FileManager.default.createSymbolicLink(atPath: tools.appending(path: "link").path, withDestinationPath: "a.txt")
        }
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: transcript.path)
        return id
    }

    func session(_ id: String) async throws -> Session {
        let all = try await SessionScanner(paths: paths).scan()
        guard let match = all.first(where: { $0.sessionID == id }) else { throw ArchiveError.missingArchive }
        return match
    }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    func transcriptExists(_ id: String) -> Bool { exists(paths.transcript(id, in: Self.folder)) }
    func cloudFiles() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: paths.cloud.appending(path: Self.folder).path)) ?? []
    }
}
