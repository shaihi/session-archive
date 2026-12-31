import Foundation

/// Packs with the system `tar`, so an archive can always be opened by hand:
/// `zstd -dc file.tar.zst | tar -x`
enum Tar {
    private static let executable = URL(filePath: "/usr/bin/tar")
    private static let chunkSize = 1 << 20

    static func pack(_ names: [String], in directory: URL, to archive: URL,
                     totalBytes: Int64, progress: (Double) -> Void) throws {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["--no-mac-metadata", "--no-xattrs", "-cf", "-", "-C", directory.path]
            + names.map { "./\($0)" }
        process.standardOutput = output

        FileManager.default.createFile(atPath: archive.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let file = try FileHandle(forWritingTo: archive)
        defer { try? file.close() }

        try run(process) {
            var done: Int64 = 0
            try Zstd.compress(from: {
                let chunk = try output.fileHandleForReading.read(upToCount: chunkSize)
                done += Int64(chunk?.count ?? 0)
                progress(min(1, Double(done) / Double(max(1, totalBytes))))
                return chunk
            }, to: { try file.write(contentsOf: $0) })
        }
        try file.synchronize()
    }

    static func unpack(_ archive: URL, into directory: URL, progress: (Double) -> Void) throws {
        let process = Process()
        let input = Pipe()
        process.executableURL = executable
        process.arguments = ["-xpf", "-", "-C", directory.path]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice

        let file = try FileHandle(forReadingFrom: archive)
        defer { try? file.close() }
        let total = try FileManager.default.attributesOfItem(atPath: archive.path)[.size] as? Int64 ?? 0

        try run(process) {
            var done: Int64 = 0
            var tarIsReading = true
            try Zstd.decompress(from: {
                let chunk = try file.read(upToCount: chunkSize)
                done += Int64(chunk?.count ?? 0)
                progress(min(1, Double(done) / Double(max(1, total))))
                return chunk
            }, to: { data in
                guard tarIsReading else { return }
                do {
                    try input.fileHandleForWriting.write(contentsOf: data)
                } catch where isBrokenPipe(error) {
                    // tar may quit at the end marker, before the padding after it. Its exit status, checked below,
                    // tells whether it really finished; reading on lets zstd check the rest of the archive.
                    tarIsReading = false
                }
            })
            try input.fileHandleForWriting.close()
        }
    }

    private static func isBrokenPipe(_ error: any Error) -> Bool {
        let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError ?? error as NSError
        return cause.domain == NSPOSIXErrorDomain && cause.code == Int(EPIPE)
    }

    /// Runs `body` while the process is alive; its stderr goes to a file so it can never block.
    private static func run(_ process: Process, body: () throws -> Void) throws {
        signal(SIGPIPE, SIG_IGN)    // a dead tar must surface as an error, not kill the app
        let log = FileManager.default.temporaryDirectory.appending(path: "tar-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: log) }
        process.standardError = try FileHandle(forWritingTo: log)

        try process.run()
        do {
            try body()
        } catch {
            process.terminate()     // no effect if tar already exited by itself
            process.waitUntilExit()
            // When tar died first, its own message explains more than the broken pipe that followed.
            try throwIfFailed(process, log: log)
            throw error
        }
        process.waitUntilExit()
        try throwIfFailed(process, log: log)
        guard process.terminationReason == .exit else { throw ArchiveError.tool("stopped unexpectedly") }
    }

    private static func throwIfFailed(_ process: Process, log: URL) throws {
        guard process.terminationReason == .exit, process.terminationStatus != 0 else { return }
        let message = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        throw ArchiveError.tool(message.isEmpty ? "exit \(process.terminationStatus)" : message)
    }
}
