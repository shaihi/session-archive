import AppKit
import SwiftUI
import Testing
@testable import ArchiveCore
@testable import SessionArchive

/// The app and the command can run at the same time.
@Suite struct SharedUseTests {
    @Test func aSessionBeingMovedCannotBeMovedAgain() async throws {
        let box = try Sandbox()
        let session = try await box.session(box.addSession())
        box.cloud.stall = true
        let archiver = box.archiver
        let first = Task { try await archiver.archive(session) { _ in } }
        while box.cloudFiles().isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        await #expect(throws: ArchiveError.alreadyMoving) { try await archiver.archive(session) { _ in } }
        box.cloud.stall = false
        try await first.value
        #expect(!box.transcriptExists(session.sessionID))
        await #expect(throws: ArchiveError.notOnThisMac) { try await archiver.archive(session) { _ in } }
    }

    @Test func restoreUsesTheNewestCopyEvenFromAnOldList() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try await box.archiver.archive(box.session(id)) { _ in }
        let old = try await box.session(id)
        try await box.archiver.restore(old) { _ in }
        try box.addSession(id: id, sideFiles: false, title: "Continued elsewhere")
        try await box.archiver.archive(box.session(id)) { _ in }

        try await box.archiver.restore(old) { _ in }
        #expect(try await box.session(id).summary.title == "Continued elsewhere")
    }

    @MainActor @Test(.timeLimit(.minutes(1))) func appRefreshesWhenTheUserReturnsToIt() async throws {
        let box = try Sandbox()
        let model = box.model()
        await model.start()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(model: model))
        try await Task.sleep(for: .milliseconds(300))
        try box.addSession()
        #expect(model.sessions.isEmpty)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        while model.sessions.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    }

    @MainActor @Test func appNoticesAFolderChosenByTheCommand() async throws {
        let box = try Sandbox()
        let model = box.model()
        await model.start()
        SaveLocation(box.defaults).choose(box.root.appending(path: "elsewhere"))
        await model.refresh()
        #expect(model.location?.lastPathComponent == "elsewhere" && model.paths.cloud.lastPathComponent == "elsewhere")

        // Also without a refresh in between.
        let id = try box.addSession()
        await model.refresh()
        SaveLocation(box.defaults).choose(box.root.appending(path: "third"))
        model.run(.archive, on: model.sessions)
        while !model.phases.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!box.transcriptExists(id) && box.exists(box.root.appending(path: "third/\(Sandbox.folder)")))
    }
}
