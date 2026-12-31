import Foundation
import Testing
@testable import ArchiveCore

/// Uses the real drives on this Mac with throwaway sessions: `CLOUD_TEST=1 swift test --filter RealCloud`
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CLOUD_TEST"] == "1")) struct RealCloudTests {
    @Test(.timeLimit(.minutes(5)), arguments: CloudProvider.available())
    func roundTrip(_ provider: CloudProvider) async throws {
        let box = try Sandbox()
        let folder = provider.root.appending(path: "Session Archive Test \(UUID().uuidString.prefix(6))/Chosen folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let paths = box.paths.saving(to: folder)
        let archiver = Archiver(paths: paths, cloud: SystemCloudDrive())
        let id = try box.addSession()
        let project = paths.projects.appending(path: Sandbox.folder)
        let original = try Inventory.records(id: id, in: project)

        let local = try #require(try await SessionScanner(paths: paths).scan().first)
        try await archiver.archive(local) { print(provider.name, $0.label) }
        #expect(!box.transcriptExists(id))
        let archived = try #require(try await SessionScanner(paths: paths).scan().first)
        var info = stat()
        #expect(stat(archived.manifest!.archiveURL.path, &info) == 0 && info.st_blocks == 0, "archive should take no local space")

        try await archiver.restore(archived) { print(provider.name, $0.label) }
        #expect(try Inventory.records(id: id, in: project).map(\.sha256) == original.map(\.sha256))
    }
}
