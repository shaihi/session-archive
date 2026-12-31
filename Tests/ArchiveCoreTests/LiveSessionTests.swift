import Foundation
import Testing
@testable import ArchiveCore

/// Moves one existing Claude session, to check that Claude can resume it afterwards:
/// `LIVE_ID=<uuid> LIVE_ACTION=archive|restore LIVE_FOLDER=<cloud folder> swift test --filter LiveSession`
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LIVE_ID"] != nil)) struct LiveSessionTests {
    @Test(.timeLimit(.minutes(5))) func move() async throws {
        let environment = ProcessInfo.processInfo.environment
        let id = try #require(environment["LIVE_ID"])
        let paths = ArchivePaths.standard.saving(to: URL(filePath: try #require(environment["LIVE_FOLDER"])))
        let archiver = Archiver(paths: paths, cloud: SystemCloudDrive())
        let session = try #require(try await SessionScanner(paths: paths).scan().first { $0.sessionID == id })
        if environment["LIVE_ACTION"] == "restore" {
            try await archiver.restore(session) { _ in }
        } else {
            try await archiver.archive(session) { _ in }
        }
    }
}
