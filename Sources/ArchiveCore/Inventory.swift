import CryptoKit
import Foundation

/// Lists and fingerprints the files that make up a session.
enum Inventory {
    struct Stamp: Equatable { let path: String; let size: Int64; let modified: Date }

    /// Relative names of the top-level items: the transcript, plus its side folder if there is one.
    static func roots(id: String, in directory: URL) -> [String] {
        ["\(id).jsonl", id].filter { FileManager.default.fileExists(atPath: directory.appending(path: $0).path) }
    }

    static func stamps(id: String, in directory: URL) throws -> [Stamp] {
        try roots(id: id, in: directory).flatMap { try walk($0, in: directory) }.sorted { $0.path < $1.path }
    }

    static func records(id: String, in directory: URL) throws -> [FileRecord] {
        try stamps(id: id, in: directory).map { stamp in
            try Task.checkCancellation()
            return FileRecord(path: stamp.path, size: stamp.size, modified: stamp.modified,
                              sha256: try hash(directory.appending(path: stamp.path)))
        }
    }

    /// Throws unless `directory` holds exactly the recorded files with identical contents.
    static func verify(_ expected: [FileRecord], id: String, in directory: URL) throws {
        let found = Dictionary(uniqueKeysWithValues: try records(id: id, in: directory).map { ($0.path, $0) })
        for file in expected where found[file.path]?.sha256 != file.sha256 || found[file.path]?.size != file.size {
            throw ArchiveError.verificationFailed(file.path)
        }
        if let extra = Set(found.keys).subtracting(expected.map(\.path)).first {
            throw ArchiveError.verificationFailed(extra)
        }
    }

    private static func walk(_ relative: String, in directory: URL) throws -> [Stamp] {
        let full = directory.appending(path: relative).path
        let attributes = try FileManager.default.attributesOfItem(atPath: full)
        if attributes[.type] as? FileAttributeType == .typeDirectory {
            return try FileManager.default.contentsOfDirectory(atPath: full)
                .flatMap { try walk("\(relative)/\($0)", in: directory) }
        }
        return [Stamp(path: relative, size: attributes[.size] as? Int64 ?? 0,
                      modified: attributes[.modificationDate] as? Date ?? .distantPast)]
    }

    private static func hash(_ url: URL) throws -> String {
        var hasher = SHA256()
        if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) {
            hasher.update(data: Data(target.utf8))
        } else {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            while let chunk = try file.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
