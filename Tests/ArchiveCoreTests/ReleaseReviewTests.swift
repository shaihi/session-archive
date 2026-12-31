import Foundation
import Testing
@testable import ArchiveCore

/// Defects found in the review before the first release.
@Suite struct ReleaseReviewTests {
    private func moveCloudFolder(_ box: Sandbox) throws -> ArchivePaths {
        let renamed = box.root.appending(path: "renamed")
        try FileManager.default.moveItem(at: box.paths.cloud, to: renamed)
        return box.paths.saving(to: renamed)
    }

    @Test func renamedSaveFolderStillRestores() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        let paths = try moveCloudFolder(box)
        let session = try #require(try await SessionScanner(paths: paths).scan().first)
        try await Archiver(paths: paths, cloud: box.cloud).restore(session) { _ in }
        #expect(box.transcriptExists(id))
    }

    @Test func archivesFromAnotherMacStayListedAfterAFolderChange() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        try FileManager.default.removeItem(at: box.paths.manifests)
        #expect(try await SessionScanner(paths: box.paths).scan().count == 1)
        let elsewhere = box.paths.saving(to: box.root.appending(path: "elsewhere"))
        #expect(try await SessionScanner(paths: elsewhere).scan().map(\.sessionID) == [id])
    }

    @Test func cancellingAtTheLastMomentKeepsLocalCopy() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        let session = try await box.session(id)
        box.cloud.onUpload = { withUnsafeCurrentTask { $0?.cancel() } }
        await #expect(throws: CancellationError.self) {
            try await Task { try await box.archiver.archive(session) { _ in } }.value
        }
        #expect(box.transcriptExists(id))
    }

    @Test func damagedArchiveIsNotReused() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        let archived = try await box.session(id)
        try await box.archiver.restore(archived) { _ in }
        try Data("cut".utf8).write(to: archived.manifest!.archiveURL)
        try await box.archiver.archive(box.session(id)) { _ in }
        try await box.archiver.restore(box.session(id)) { _ in }
        #expect(box.transcriptExists(id))
    }

    /// Claude deletes conversations by file date (30 days by default), so one from long ago must not come back looking old.
    @Test func restoredSessionLooksRecentlyUsed() async throws {
        let box = try Sandbox()
        let id = try box.addSession(age: 90 * 86_400)
        try await box.archiver.archive(box.session(id)) { _ in }
        try await box.archiver.restore(box.session(id)) { _ in }
        let files = try Inventory.stamps(id: id, in: box.paths.projects.appending(path: Sandbox.folder))
            .filter { !$0.path.hasSuffix("/link") }
        #expect(files.count == 2 && files.allSatisfy { Date.now.timeIntervalSince($0.modified) < 600 })
        // And it can be moved back at once.
        try await box.archiver.archive(box.session(id)) { _ in }
        #expect(!box.transcriptExists(id))
    }
}
