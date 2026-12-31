import AppKit
import Sparkle
import Testing
@testable import SessionArchive

@MainActor @Suite struct UpdatesTests {
    private func waitUntilIdle(_ model: AppModel) async throws {
        while model.isMoving { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func aRestartWaitsForEveryMoveToEnd() async throws {
        let box = try Sandbox()
        try box.addSession(); try box.addSession()
        let model = box.model()
        await model.start()
        var restarts = 0
        model.run(.archive, on: model.sessions)
        #expect(model.isMoving)
        model.whenIdle { restarts += 1 }
        #expect(restarts == 0)
        try await waitUntilIdle(model)
        #expect(restarts == 1)
        #expect(model.sessions.allSatisfy { $0.location == .cloud })

        // It runs once, not after every later move.
        model.run(.restore, on: model.sessions)
        try await waitUntilIdle(model)
        #expect(restarts == 1)
    }

    @Test func aRestartWithNothingMovingHappensAtOnce() async throws {
        let model = try Sandbox().model()
        var restarted = false
        model.whenIdle { restarted = true }
        #expect(restarted && !model.isMoving)
    }

    @Test func aRestartAlsoWaitsForAMoveThatFails() async throws {
        let box = try Sandbox()
        try box.addSession()
        box.cloud.uploadError = CocoaError(.fileWriteUnknown)
        let model = box.model()
        await model.start()
        var restarted = false
        model.run(.archive, on: model.sessions)
        model.whenIdle { restarted = true }
        try await waitUntilIdle(model)
        #expect(restarted && !model.failures.isEmpty)
    }

    @Test func theUpdaterIsToldToWaitOnlyDuringAMove() async throws {
        let box = try Sandbox()
        try box.addSession()
        let model = box.model()
        await model.start()
        let updates = Updates(model: model, info: nil)
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
        var restarted = false
        func postpones() -> Bool {
            updates.updater(updater, shouldPostponeRelaunchForUpdate: .empty(), untilInvokingBlock: { restarted = true })
        }
        #expect(!postpones() && !restarted)
        model.run(.archive, on: model.sessions)
        #expect(postpones() && !restarted)
        try await waitUntilIdle(model)
        #expect(restarted)
    }

    @Test func quittingDuringAMoveEndsItCleanlyFirst() async throws {
        let box = try Sandbox()
        let ids = try [box.addSession(), box.addSession()]
        box.cloud.stall = true     // an upload that would take for ever
        let model = box.model()
        let delegate = AppDelegate()
        delegate.model = model
        var replies = 0
        delegate.reply = { replies += 1 }
        await model.start()
        #expect(delegate.applicationShouldTerminate(.shared) == .terminateNow)

        model.run(.archive, on: model.sessions)
        #expect(delegate.applicationShouldTerminate(.shared) == .terminateLater)
        #expect(replies == 0)
        try await waitUntilIdle(model)
        #expect(replies == 1 && model.failures.isEmpty && model.phases.isEmpty)
        #expect(ids.allSatisfy(box.transcriptExists))
    }

    /// Tests and copies built from source have no feed, so they never look for updates.
    @Test func onlyAReleasedCopyLooksForUpdates() throws {
        #expect(Updates.isReleased(["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": "key"]))
        #expect(!Updates.isReleased(["SUFeedURL": "https://example.com/appcast.xml"]))
        #expect(!Updates.isReleased([:]))
        #expect(!Updates.isReleased(nil))
        #expect(!Updates(model: try Sandbox().model(), info: nil).isAvailable)
    }
}
