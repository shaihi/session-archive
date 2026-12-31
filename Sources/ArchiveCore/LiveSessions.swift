import Foundation

/// Decides whether a session might still be written to.
struct LiveSessions: Sendable {
    private struct Entry: Decodable { let pid: Int32; let sessionId: String }
    static let quietPeriod: TimeInterval = 120

    let directory: URL

    /// Session IDs that Claude Code registers for processes that are still alive.
    func runningIDs() -> Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return Set(files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let data = try? Data(contentsOf: file),
                  let entry = try? JSONDecoder().decode(Entry.self, from: data),
                  kill(entry.pid, 0) == 0 || errno == EPERM else { return nil }
            return entry.sessionId.lowercased()
        })
    }

    func requireIdle(id: String, transcript: URL) throws {
        if runningIDs().contains(id.lowercased()) { throw ArchiveError.sessionInUse("Claude is running it") }
        let modified = try FileManager.default.attributesOfItem(atPath: transcript.path)[.modificationDate] as? Date
        if let modified, Date.now.timeIntervalSince(modified) < Self.quietPeriod {
            throw ArchiveError.sessionInUse("written to in the last 2 minutes")
        }
        if try isOpen(transcript) { throw ArchiveError.sessionInUse("another program has it open") }
    }

    private func isOpen(_ url: URL) throws -> Bool {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: "/usr/sbin/lsof")
        process.arguments = ["-t", "--", url.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let owners = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return !owners.isEmpty
    }
}
