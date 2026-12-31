import Foundation
import Testing
@testable import ArchiveCore

@Suite struct ArchiverTests {
    @Test func roundTripRestoresIdenticalFiles() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        let project = box.paths.projects.appending(path: Sandbox.folder)
        let original = try Inventory.records(id: id, in: project)

        try await box.archiver.archive(box.session(id)) { _ in }
        #expect(!box.transcriptExists(id))
        #expect(!box.exists(box.paths.sideFolder(id, in: Sandbox.folder)))
        let archived = try await box.session(id)
        #expect(archived.location == .cloud)
        #expect(archived.summary.title == "Trip film plan")
        #expect(archived.manifest!.archiveSize < archived.manifest!.originalSize)
        #expect(box.cloud.evicted == [archived.manifest!.archiveName])

        try await box.archiver.restore(archived) { _ in }
        let restored = try Inventory.records(id: id, in: project)
        #expect(restored.map(\.path) == original.map(\.path))
        #expect(restored.map(\.sha256) == original.map(\.sha256))
        let after = try await box.session(id)
        #expect(after.location == .local && after.manifest != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.paths.staging.path).isEmpty)
    }

    @Test func unchangedSessionReusesItsArchiveAndChangedOneAddsAVersion() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        let first = box.cloudFiles().sorted()
        try await box.archiver.restore(box.session(id)) { _ in }
        try await box.archiver.archive(box.session(id)) { _ in }
        #expect(box.cloudFiles().sorted() == first)

        try await box.archiver.restore(box.session(id)) { _ in }
        try box.addSession(id: id, sideFiles: false)
        try await box.archiver.archive(box.session(id)) { _ in }
        #expect(box.cloudFiles().count == 4)
        #expect(Set(box.cloudFiles()).isSuperset(of: first), "the older version must survive")
    }

    @Test func sameIDInTwoFoldersKeepsBothSessions() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try box.addSession(id: id, folder: "-other")
        let both = try await SessionScanner(paths: box.paths).scan()
        #expect(both.count == 2 && both.allSatisfy { $0.sessionID == id })
        for session in both { try await box.archiver.archive(session) { _ in } }

        let archived = try await SessionScanner(paths: box.paths).scan()
        #expect(archived.count == 2)
        for session in archived { try await box.archiver.restore(session) { _ in } }
        let restored = try await SessionScanner(paths: box.paths).scan()
        #expect(Set(restored.map(\.projectFolder)) == [Sandbox.folder, "-other"])
        #expect(restored.allSatisfy { $0.location == .local })
    }

    @Test func changingTheFolderKeepsEarlierArchivesRestorable() async throws {
        let box = try Sandbox()
        let (a, b) = (try box.addSession(), try box.addSession())
        try await box.archiver.archive(box.session(a)) { _ in }
        let elsewhere = box.paths.saving(to: box.root.appending(path: "other drive"))
        try await Archiver(paths: elsewhere, cloud: box.cloud).archive(box.session(b)) { _ in }
        let sessions = try await SessionScanner(paths: elsewhere).scan()
        #expect(Set(sessions.compactMap { $0.manifest?.root }) == [box.paths.cloud.path, elsewhere.cloud.path])
        for session in sessions { try await Archiver(paths: elsewhere, cloud: box.cloud).restore(session) { _ in } }
        #expect(box.transcriptExists(a) && box.transcriptExists(b))
    }

    @Test func tarFailureReportsItsOwnMessage() throws {
        let box = try Sandbox()
        #expect(throws: ArchiveError.self) {
            try Tar.pack(["missing.jsonl"], in: box.root, to: box.root.appending(path: "x"), totalBytes: 1) { _ in }
        }
    }

    @Test(arguments: ["upload", "evict", "offline"])
    func cloudFailureKeepsLocalCopy(_ failure: String) async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        switch failure {
        case "upload": box.cloud.uploadError = ArchiveError.cloud("quota")
        case "evict": box.cloud.evictError = ArchiveError.cloud("busy")
        default: box.cloud.available = false
        }
        let session = try await box.session(id)
        await #expect(throws: ArchiveError.self) { try await box.archiver.archive(session) { _ in } }
        #expect(box.transcriptExists(id))
        #expect(box.exists(box.paths.sideFolder(id, in: Sandbox.folder)))
        #expect(try await box.session(id).location == .local)
    }

    @Test func interruptedUploadResumesWithoutASecondArchive() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        box.cloud.uploadError = CancellationError()
        try? await box.archiver.archive(box.session(id)) { _ in }
        box.cloud.uploadError = nil
        try await box.archiver.archive(box.session(id)) { _ in }
        #expect(box.cloudFiles().count == 2)
        #expect(!box.transcriptExists(id))
    }

    @Test func changeDuringUploadKeepsLocalCopy() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        let side = box.paths.sideFolder(id, in: Sandbox.folder).appending(path: "new.txt")
        box.cloud.onUpload = { try Data("late".utf8).write(to: side) }
        let session = try await box.session(id)
        await #expect(throws: ArchiveError.changedDuringArchive) { try await box.archiver.archive(session) { _ in } }
        #expect(box.transcriptExists(id) && box.exists(side))
    }

    @Test func refusesSessionsInUse() async throws {
        let box = try Sandbox()
        let recent = try await box.session(box.addSession(age: 5))
        await #expect(throws: ArchiveError.self) { try await box.archiver.archive(recent) { _ in } }

        let running = try box.addSession()
        try Data(#"{"pid":\#(getpid()),"sessionId":"\#(running)"}"#.utf8).write(to: box.paths.liveSessions.appending(path: "1.json"))
        let live = try await box.session(running)
        #expect(live.isRunning)
        await #expect(throws: ArchiveError.self) { try await box.archiver.archive(live) { _ in } }

        let open = try box.addSession()
        let handle = try FileHandle(forReadingFrom: box.paths.transcript(open, in: Sandbox.folder))
        let held = try await box.session(open)
        await #expect(throws: ArchiveError.self) { try await box.archiver.archive(held) { _ in } }
        try handle.close()
        #expect(box.transcriptExists(recent.sessionID) && box.transcriptExists(running) && box.transcriptExists(open))
    }

    @Test func restoreRejectsDamagedArchive() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        let archived = try await box.session(id)
        let file = archived.manifest!.archiveURL
        var bytes = try Data(contentsOf: file)
        bytes[bytes.count / 2] ^= 0xFF
        try bytes.write(to: file)
        await #expect(throws: (any Error).self) { try await box.archiver.restore(archived) { _ in } }
        try bytes.prefix(bytes.count / 2).write(to: file)
        await #expect(throws: (any Error).self) { try await box.archiver.restore(archived) { _ in } }
        #expect(!box.transcriptExists(id))
    }

    @Test func restoreNeverOverwrites() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        let archived = try await box.session(id)

        let side = box.paths.sideFolder(id, in: Sandbox.folder)
        try FileManager.default.createDirectory(at: side, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: side.appending(path: "other.txt"))
        await #expect(throws: ArchiveError.sideFolderConflict(side.path)) { try await box.archiver.restore(archived) { _ in } }

        try FileManager.default.removeItem(at: side)
        try box.addSession(id: id, sideFiles: false)
        await #expect(throws: ArchiveError.alreadyLocal) { try await box.archiver.restore(archived) { _ in } }
    }

    @Test func rejectsPathsOutsideTheProjectsFolder() async throws {
        let box = try Sandbox()
        let summary = TranscriptSummary(title: "", firstPrompt: "", workingDirectory: nil)
        for (id, folder) in [("../../etc", "ok"), (UUID().uuidString, ".."), (UUID().uuidString, "a/b")] {
            let session = Session(sessionID: id, projectFolder: folder, summary: summary, location: .local, size: 0,
                                  lastUsed: .now, isRunning: false, manifest: nil)
            await #expect(throws: ArchiveError.self) { try await box.archiver.archive(session) { _ in } }
        }
    }
}
