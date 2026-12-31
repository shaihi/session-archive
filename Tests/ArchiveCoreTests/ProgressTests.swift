import Foundation
import Synchronization
import Testing
@testable import ArchiveCore

@Suite struct ProgressTests {
    private func phases(_ move: (@escaping Archiver.Progress) async throws -> Void) async rethrows -> [Phase] {
        let seen = Mutex<[Phase]>([])
        try await move { phase in seen.withLock { $0.append(phase) } }
        return seen.withLock { $0 }
    }

    @Test func transfersShowHowFarTheyAre() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        box.cloud.steps = [0.25, 0.75]
        let local = try await box.session(id)
        let up = try await phases { try await box.archiver.archive(local, progress: $0) }
        #expect(up.filter { $0.label == "Uploading" } == [.uploading(nil), .uploading(0.25), .uploading(0.75)])
        let archived = try await box.session(id)
        let down = try await phases { try await box.archiver.restore(archived, progress: $0) }
        #expect(down.filter { $0.label == "Downloading" } == [.downloading(nil), .downloading(0.25), .downloading(0.75)])
    }

    @Test func statusShowsAPercentageOnlyWhenOneIsKnown() {
        #expect(Phase.uploading(0.427).status == "Uploading 42%")
        #expect(Phase.uploading(nil).status == "Uploading")
        #expect(Phase.compressing(1).status == "Making it smaller 100%")
        #expect(Phase.verifying.status == "Double-checking the copy")
    }

    /// OneDrive says "uploaded" as soon as it has taken the file, and frees it only when the server has it.
    @Test func oneDriveGetsTimeToUploadBeforeItMustFreeTheCopy() async throws {
        let oneDrive = CloudProvider.oneDrive(folder: "OneDrive-Personal")
        #expect(SystemCloudDrive.evictLimit(oneDrive, afterUpload: true) == SystemCloudDrive.transferLimit)
        #expect(SystemCloudDrive.evictLimit(oneDrive, afterUpload: false) < 60)
        #expect(SystemCloudDrive.evictLimit(.iCloud, afterUpload: true) < 60)
        #expect(SystemCloudDrive.requestInterval(after: 5) < 1)
        #expect(SystemCloudDrive.requestInterval(after: 3600) == 15)
        #expect(!oneDrive.reportsUploadProgress && CloudProvider.iCloud.reportsUploadProgress)

        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        try await box.archiver.restore(box.session(id)) { _ in }
        #expect(box.cloud.evictedAfterUpload == [true, false])
    }

    @Test func aSlowTransferGetsMoreTimeOnlyWhileItAdvances() {
        let start = Date(timeIntervalSince1970: 0)
        let first = Deadline(limit: 60, now: start)
        #expect(first.end == start.addingTimeInterval(60))
        let further = first.extended(by: 0.1, now: start.addingTimeInterval(50))
        #expect(further.end == start.addingTimeInterval(110))
        #expect(further.extended(by: 0.1, now: start.addingTimeInterval(100)).end == further.end)
        #expect(further.extended(by: 0.05, now: start.addingTimeInterval(100)).end == further.end)
    }

    @Test(.timeLimit(.minutes(1))) func readsTheProgressADrivePublishesForAFile() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "progress-\(UUID().uuidString)")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let watched = TransferProgress(of: file)
        #expect(watched.fraction == nil)
        let published = Progress(totalUnitCount: 100)
        published.kind = .file
        published.fileURL = file
        published.publish()
        defer { published.unpublish() }
        published.completedUnitCount = 40
        while watched.fraction != 0.4 { try await Task.sleep(for: .milliseconds(50)) }
    }
}
