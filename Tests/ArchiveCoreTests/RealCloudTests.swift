import Foundation
import Testing
@testable import ArchiveCore

/// Uses the real drives on this Mac with throwaway sessions: `CLOUD_TEST=1 swift test --filter RealCloud`
/// `CLOUD_MB=100` makes them large enough to watch the percentages.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CLOUD_TEST"] == "1")) struct RealCloudTests {
    @Test(.timeLimit(.minutes(15)), arguments: CloudProvider.available())
    func roundTrip(_ provider: CloudProvider) async throws {
        let box = try Sandbox()
        let folder = provider.root.appending(path: "Session Archive Test \(UUID().uuidString.prefix(6))/Chosen folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let paths = box.paths.saving(to: folder)
        let archiver = Archiver(paths: paths, cloud: SystemCloudDrive())
        let id = try box.addSession(bytes: (Int(ProcessInfo.processInfo.environment["CLOUD_MB"] ?? "") ?? 0) * 1_000_000 + 200_000)
        let project = paths.projects.appending(path: Sandbox.folder)
        let original = try Inventory.records(id: id, in: project)

        let local = try #require(try await SessionScanner(paths: paths).scan().first)
        let start = Date.now
        let report: Archiver.Progress = { print(Int(Date.now.timeIntervalSince(start)), provider.name, $0.status) }
        try await archiver.archive(local, progress: report)
        #expect(!box.transcriptExists(id))
        let archived = try #require(try await SessionScanner(paths: paths).scan().first)
        var info = stat()
        #expect(stat(archived.manifest!.archiveURL.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0, "archive should be in the cloud only")

        try await archiver.restore(archived, progress: report)
        #expect(try Inventory.records(id: id, in: project).map(\.sha256) == original.map(\.sha256))
    }
}
