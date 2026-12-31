import Foundation
import Testing
@testable import ArchiveCore
@testable import SessionArchive

@MainActor @Suite struct AppModelTests {
    private func finish(_ model: AppModel, _ id: String) async throws {
        while model.phases[id] != nil { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func buttonsMoveSessionsBothWaysAndUpdateTheList() async throws {
        let box = try Sandbox()
        let ids = try [box.addSession(), box.addSession()].map { "\(Sandbox.folder)/\($0)" }
        let model = box.model()
        await model.start()
        #expect(model.visible.count == 2)

        model.run(.archive, on: model.sessions)
        #expect(model.phases.count == 2)
        for id in ids { try await finish(model, id) }
        #expect(model.failures.isEmpty)
        #expect(model.sessions.allSatisfy { $0.location == .cloud } && model.localSize == 0 && model.freedSize > 0)
        model.filter = .local
        #expect(model.visible.isEmpty)

        model.run(.restore, on: model.sessions.filter { $0.id == ids[0] })
        try await finish(model, ids[0])
        #expect(model.visible.map(\.id) == [ids[0]])
        #expect(model.sessions.first { $0.id == ids[1] }?.location == .cloud)
    }

    @Test func failureIsShownAndCancelKeepsTheSession() async throws {
        let box = try Sandbox()
        let sessionID = try box.addSession()
        let id = "\(Sandbox.folder)/\(sessionID)"
        box.cloud.uploadError = ArchiveError.cloud("quota")
        let model = box.model()
        await model.start()
        model.run(.archive, on: model.sessions)
        try await finish(model, id)
        #expect(model.failures[id]?.contains("quota") == true)

        box.cloud.uploadError = nil
        model.run(.archive, on: model.sessions)
        model.cancel(id)
        try await finish(model, id)
        #expect(model.failures[id] == nil && box.transcriptExists(sessionID))
    }

    @Test func cancellingAQueuedJobRemovesItAtOnce() async throws {
        let box = try Sandbox()
        try box.addSession(); try box.addSession()
        let model = box.model()
        await model.start()
        let (first, second) = (model.sessions[0].id, model.sessions[1].id)
        model.run(.archive, on: model.sessions)
        model.cancel(second)
        #expect(model.phases[second] == nil && model.phases[first] != nil)
        try await finish(model, first)
        #expect(model.sessions.first { $0.id == first }?.location == .cloud)
        #expect(model.sessions.first { $0.id == second }?.location == .local)
    }

    @Test func searchMatchesTitleFolderAndID() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        let model = box.model()
        await model.start()
        for (query, count) in [("trip film", 1), ("/projects/demo", 1), (String(id.prefix(8)), 1), ("nothing", 0)] {
            model.search = query
            #expect(model.visible.count == count)
        }
    }

    @Test func asksForAFolderBeforeTheFirstMoveAndRemembersIt() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        let model = box.model(located: false)
        await model.start()
        #expect(model.isChoosingLocation)
        model.isChoosingLocation = false
        model.run(.archive, on: model.sessions)
        #expect(model.isChoosingLocation && model.phases.isEmpty && box.transcriptExists(id))
        await model.setLocation(box.paths.cloud)
        #expect(box.model(located: false).location?.lastPathComponent == "cloud")
    }
}
