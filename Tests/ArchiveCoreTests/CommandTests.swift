import ArgumentParser
import Foundation
import Synchronization
import Testing
@testable import ArchiveCommand
@testable import ArchiveCore

/// Collects what the command would print.
final class Transcript: Sendable {
    private let lines = Mutex<[String]>([])
    var text: String { lines.withLock { $0.joined(separator: "\n") } }
    var console: Console { Console(print: { line in self.lines.withLock { $0.append(line) } }, status: { _ in }) }
}

@Suite struct CommandTests {
    private let output = Transcript()

    private func workspace(_ box: Sandbox, located: Bool = true) -> Workspace {
        if located { box.defaults.set(box.paths.cloud.path, forKey: SaveLocation.key) }
        return Workspace(paths: box.paths, cloud: box.cloud, location: SaveLocation(box.defaults))
    }

    private func mover(_ box: Sandbox, located: Bool = true) -> Mover {
        Mover(workspace: workspace(box, located: located), console: output.console)
    }

    // MARK: Moving

    @Test func movesByShortIDBothWays() async throws {
        let box = try Sandbox()
        let id = try box.addSession(), other = try box.addSession()
        #expect(try await mover(box).move(.archive, [String(id.prefix(8))]))
        #expect(!box.transcriptExists(id) && box.transcriptExists(other))
        #expect(output.text.contains("Trip film plan"))

        #expect(try await mover(box).move(.restore, [id]))
        #expect(box.transcriptExists(id) && output.text.contains("claude --resume \(id)"))
    }

    @Test func sessionsAlreadyInPlaceAreNotFailures() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        #expect(try await mover(box).move(.restore, [id]))
        #expect(output.text.contains("Already on this Mac"))
        #expect(try await mover(box).move(.archive, [id, String(id.prefix(9))]))
        #expect(box.cloudFiles().count == 2, "naming a session twice moves it once")
        #expect(try await mover(box).move(.archive, [id]))
        #expect(output.text.contains("Already in the cloud"))
    }

    @Test func oneFailureIsReportedAndTheOthersStillMove() async throws {
        let box = try Sandbox()
        let busy = try box.addSession(age: 5), idle = try box.addSession()
        #expect(try await mover(box).move(.archive, [busy, idle]) == false)
        #expect(box.transcriptExists(busy) && !box.transcriptExists(idle))
        #expect(output.text.contains("in use"))
    }

    @Test func nothingMovesWhenAnyIDIsWrongOrNoFolderIsChosen() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        await #expect(throws: CommandError.noFolder) { try await mover(box, located: false).move(.archive, [id]) }
        await #expect(throws: CommandError.self) { try await mover(box).move(.archive, [id, "ffffffff-none"]) }
        #expect(box.transcriptExists(id) && box.cloudFiles().isEmpty)
    }

    @Test func stoppingKeepsTheSessionAndSkipsTheRest() async throws {
        let box = try Sandbox()
        let ids = try [box.addSession(), box.addSession()]
        box.cloud.stall = true
        let mover = mover(box)
        let task = Task { try await mover.move(.archive, ids) }
        while box.cloudFiles().isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ids.allSatisfy(box.transcriptExists))
        #expect(output.text.contains("Stopped. Not moved:") && output.text.components(separatedBy: "Trip film plan").count == 3)
    }

    @Test func aProblemAfterTheMoveIsNotReportedAsNotMoved() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        _ = try await mover(box).move(.archive, [id])
        let manifests = box.paths.support.appending(path: "manifests").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: manifests)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: manifests) }
        #expect(try await mover(box).move(.restore, [id]) == false)
        #expect(box.transcriptExists(id) && !output.text.contains("Not moved") && output.text.contains("Moved, but with a problem"))
    }

    // MARK: Choosing sessions

    @Test func idsMustNameExactlyOneSession() async throws {
        let box = try Sandbox()
        let first = "aaaa1111-0000-4000-8000-000000000001", second = "aaaa2222-0000-4000-8000-000000000002"
        try box.addSession(id: first); try box.addSession(id: second)
        try box.addSession(id: second, folder: "-Users-me-other")
        let sessions = try await SessionScanner(paths: box.paths).scan()
        #expect(try sessions.named("AAAA1").sessionID == first)
        // The suggested name has to survive being typed: project folders start with a dash.
        let suggested = try ArchiveSessions.parse(["\(second)@-Users-me-other"]).ids[0]
        #expect(try sessions.named(suggested).projectFolder == "-Users-me-other")
        #expect(throws: CommandError.unclearID(second, ["\(second)@\(Sandbox.folder)", "\(second)@-Users-me-other"].sorted())) {
            try sessions.named(second)
        }
        for unclear in ["aaaa", second, "aaa", "", "bbbb"] {
            #expect(throws: CommandError.self) { try sessions.named(unclear) }
        }
    }

    // MARK: Listing

    @Test func listFiltersSortsAndShowsBothPlaces() async throws {
        let box = try Sandbox()
        let small = try box.addSession(title: "Small one", bytes: 1000), big = try box.addSession(title: "Big one")
        _ = try await mover(box).move(.archive, [small])
        let sessions = try await SessionScanner(paths: box.paths).scan()

        func titles(_ arguments: String...) throws -> [String] { try ListCommand.parse(arguments).select(sessions).map(\.title) }
        #expect(try titles() == ["Big one", "Small one"])
        #expect(try titles("--mac") == ["Big one"])
        #expect(try titles("--cloud") == ["Small one"])
        #expect(try titles("--search", "small") == ["Small one"])
        #expect(try titles("--sort", "name") == ["Big one", "Small one"])
        #expect(throws: (any Error).self) { try ListCommand.parse(["--sort", "colour"]) }

        let table = Listing.table(sessions, width: nil)
        #expect(table.count == 3 && table.contains { $0.contains(big.prefix(8)) && $0.contains("Mac") && $0.contains("Big one") })
        #expect(Listing.table(sessions, width: 60).allSatisfy { $0.count <= 60 })
    }

    @Test func jsonHasWhatScriptsNeed() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        _ = try await mover(box).move(.archive, [id])
        let json = try Listing.json(await SessionScanner(paths: box.paths).scan())
        let rows = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        let row = try #require(rows.first)
        #expect(row["sessionID"] as? String == id && row["location"] as? String == "cloud")
        #expect(row["title"] as? String == "Trip film plan" && row["project"] as? String == "/Users/me/Projects/demo")
        #expect((row["savedCopy"] as? String)?.hasSuffix(".tar.zst") == true && row["size"] as? Int ?? 0 > 0)
        #expect(try Listing.json([]).filter { !$0.isWhitespace } == "[]")
    }

    @Test func titlesCannotControlTheTerminal() {
        #expect("Red \u{1B}[31malert\nnext\u{9B}x".plain == "Red  [31malert next x")
        #expect("a\u{202E}b".plain == "ab" && "שלום 👩‍💻".plain == "שלום 👩‍💻")
    }

    // MARK: Save folder

    @Test func folderIsCheckedBeforeItIsSaved() throws {
        let box = try Sandbox()
        let workspace = workspace(box, located: false)
        try FileManager.default.createDirectory(at: box.paths.cloud, withIntermediateDirectories: true)
        let new = box.paths.cloud.appending(path: "New")

        box.cloud.available = false
        #expect(throws: ArchiveError.self) { try workspace.choose(new) }
        #expect(workspace.location.folder == nil && !box.exists(new))

        box.cloud.available = true
        #expect(throws: CommandError.self) { try workspace.choose(box.paths.cloud.appending(path: "Typo/Deeper")) }
        let file = box.paths.cloud.appending(path: "file")
        try Data().write(to: file)
        #expect(throws: CommandError.self) { try workspace.choose(file) }
        try workspace.choose(new)
        #expect(workspace.location.folder?.lastPathComponent == "New" && box.exists(new))
    }

    @Test func findsTheAppItIsPartOfThroughALink() throws {
        let box = try Sandbox()
        let app = box.root.appending(path: "Session Archive.app"), tool = app.appending(path: "Contents/Helpers/session-archive")
        try FileManager.default.createDirectory(at: tool.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: tool)
        let info = ["CFBundleIdentifier": "test.app", "CFBundleShortVersionString": "9.8.7"]
        try PropertyListEncoder().encode(info).write(to: app.appending(path: "Contents/Info.plist"))
        let link = box.root.appending(path: "session-archive")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: tool)

        let host = try #require(HostApp(executable: link))
        #expect(host.identifier == "test.app" && host.version == "9.8.7")
        #expect(HostApp(executable: URL(filePath: "/bin/ls")) == nil)
    }

    /// Homebrew installs the command without the app, so it carries its own version and settings name.
    @Test func standaloneCommandMatchesTheRelease() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let version = try String(contentsOf: root.appending(path: "VERSION"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(Release.version == version)
        let script = try String(contentsOf: root.appending(path: "scripts/install.sh"), encoding: .utf8)
        #expect(script.contains("--release) identifier=\(Release.identifier);"))
    }
}
