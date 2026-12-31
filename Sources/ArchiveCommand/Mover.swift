import ArchiveCore
import Foundation

/// Moves the named sessions one after the other and says what happened to each.
struct Mover: Sendable {
    enum Action { case archive, restore }

    let workspace: Workspace
    let console: Console

    /// False when at least one session could not be moved. Nothing moves unless every ID is clear.
    func move(_ action: Action, _ ids: [String]) async throws -> Bool {
        if action == .archive && workspace.location.folder == nil { throw CommandError.noFolder }
        let archiver = Archiver(paths: workspace.paths, cloud: workspace.cloud)
        archiver.cleanUp()
        let all = try await workspace.scan()
        let sessions = try ids.map(all.named).reduce(into: [Session]()) { unique, session in
            if !unique.contains(where: { $0.id == session.id }) { unique.append(session) }
        }
        var succeeded = true
        for (index, session) in sessions.enumerated() {
            do {
                try Task.checkCancellation()
                succeeded = try await move(action, session, with: archiver) && succeeded
            } catch is CancellationError {
                console.print((["Stopped. Not moved:"] + sessions[index...].map { "  \($0.title.plain)" }).joined(separator: "\n"))
                throw CancellationError()
            }
        }
        return succeeded
    }

    private func move(_ action: Action, _ session: Session, with archiver: Archiver) async throws -> Bool {
        let title = session.title.plain
        let report: Archiver.Progress = { phase in
            let percent = phase.fraction.map { " \(Int($0 * 100))%" } ?? ""
            console.status("\(phase.label)\(percent): \(title)")
        }
        defer { console.status(nil) }
        do {
            switch (action, session.location) {
            case (.archive, .cloud): console.print("Already in the cloud: \(title)")
            case (.restore, .local): console.print("Already on this Mac: \(title)")
            case (.archive, .local):
                try await archiver.archive(session, progress: report)
                console.status(nil)
                console.print("Moved to the cloud, \(session.size.formatted(.byteCount(style: .file))) freed: \(title)")
            case (.restore, .cloud):
                try await archiver.restore(session, progress: report)
                console.status(nil)
                console.print("Back on this Mac: \(title)\n  claude --resume \(session.sessionID)")
            }
            return true
        } catch {
            console.status(nil)
            let transcript = workspace.paths.transcript(session.sessionID, in: session.projectFolder)
            let moved = FileManager.default.fileExists(atPath: transcript.path) == (action == .restore)
            // Stopping can also surface as an error from a helper program that was stopped with it.
            if Task.isCancelled && !moved { throw CancellationError() }
            console.print("\(moved ? "Moved, but with a problem" : "Not moved"): \(title)\n  \(error.localizedDescription.plain)")
            return false
        }
    }
}
