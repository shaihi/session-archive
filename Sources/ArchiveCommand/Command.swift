import AppKit
import ArchiveCore
import ArgumentParser
import Foundation

@main
struct SessionArchiveCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "session-archive",
        abstract: "Move Claude Code conversations to iCloud Drive or OneDrive, and back.",
        discussion: "Without a subcommand, this opens the app if it is installed.",
        version: HostApp.current?.version ?? Release.version,
        subcommands: [ListCommand.self, ArchiveSessions.self, RestoreSessions.self, FolderCommand.self])

    func run() async throws {
        guard let app = HostApp.current?.url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: Release.identifier) else {
            throw CleanExit.helpRequest(self)
        }
        let opener = try Process.run(URL(filePath: "/usr/bin/open"), arguments: [app.path])
        opener.waitUntilExit()
        guard opener.terminationStatus == 0 else { throw ExitCode.failure }
    }
}

struct ListCommand: AsyncParsableCommand {
    enum Place: String, EnumerableFlag {
        case mac, cloud
        static func help(for value: Place) -> ArgumentHelp? {
            value == .mac ? "Only conversations on this Mac." : "Only conversations in the cloud."
        }
    }

    static let configuration = CommandConfiguration(commandName: "list", abstract: "Show your conversations.")

    @Flag(exclusivity: .exclusive) var place: Place?
    @Option(help: "Only conversations whose title, first message, project or ID contains this text.") var search = ""
    @Option(help: "Largest, newest or alphabetical first.") var sort = SessionOrder.size
    @Flag(help: "Print JSON, with full IDs and paths.") var json = false

    func select(_ sessions: [Session]) -> [Session] {
        sessions
            .filter { place == nil || (place == .mac) == ($0.location == .local) }
            .filter { $0.matches(search) }
            .sorted(by: sort)
    }

    func run() async throws {
        let sessions = select(try await Workspace.current().scan())
        if json { return print(try Listing.json(sessions)) }
        guard !sessions.isEmpty else { return Console.standard.note("No conversations found.") }
        Listing.table(sessions, width: Console.width).forEach { print($0) }
    }
}

struct ArchiveSessions: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "archive", abstract: "Move conversations to the cloud and free their space on this Mac.")
    @Argument(help: "Session IDs from the list. The first few characters are enough.") var ids: [String]

    func run() async throws { try await move(.archive, ids) }
}

struct RestoreSessions: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "restore", abstract: "Bring conversations back to this Mac.")
    @Argument(help: "Session IDs from the list. The first few characters are enough.") var ids: [String]

    func run() async throws { try await move(.restore, ids) }
}

struct FolderCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "folder", abstract: "Show or choose the cloud folder new archives go to.",
        discussion: "The app uses the same folder. Conversations you have already moved stay where they are.")
    @Argument(help: "A folder in iCloud Drive or OneDrive. It is created if only its last part is missing.") var path: String?

    func run() throws {
        let workspace = Workspace.current()
        if let path {
            let folder = try workspace.choose(URL(filePath: path))
            print("New archives will be saved in \(CloudProvider.containing(folder)?.displayPath(of: folder) ?? folder.path)".plain)
            Console.standard.note("Archives are compressed, not encrypted. Conversations can contain private files and passwords.")
        } else if let folder = workspace.location.folder {
            print(folder.path)
        } else {
            throw CommandError.noFolder
        }
    }
}

private func move(_ action: Mover.Action, _ ids: [String]) async throws {
    let succeeded = try await stoppable { try await Mover(workspace: .current(), console: .standard).move(action, ids) }
    if !succeeded { throw ExitCode.failure }
}

/// Lets Ctrl-C end the work safely. Pressing it again ends the command at once.
private func stoppable<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
    let task = Task { try await work() }
    let sources = [SIGINT, SIGTERM].map { number in
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
        source.setEventHandler {
            signal(number, SIG_DFL)
            task.cancel()
        }
        source.activate()
        return source
    }
    defer { sources.forEach { $0.cancel() } }
    do { return try await task.value } catch is CancellationError { throw ExitCode(128 + SIGINT) }
}

extension SessionOrder: ExpressibleByArgument {}
