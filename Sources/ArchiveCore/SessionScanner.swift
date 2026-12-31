import Foundation

/// Lists local and archived sessions. Summaries are cached by size and date, so rescans are fast.
public struct SessionScanner: Sendable {
    private struct CacheEntry: Codable, Sendable { let size: Int64; let modified: Date; let summary: TranscriptSummary }
    private struct Found: Sendable { let id: String; let folder: String; let url: URL; let size: Int64; let modified: Date }

    let paths: ArchivePaths

    public init(paths: ArchivePaths) { self.paths = paths }

    public func scan() async throws -> [Session] {
        let manifests = ManifestStore(paths: paths).all()
        let running = LiveSessions(directory: paths.liveSessions).runningIDs()
        let cache = loadCache()

        let local = try await withThrowingTaskGroup(of: (Session, CacheEntry)?.self) { group in
            for found in try transcripts() {
                group.addTask {
                    let hit = cache[found.url.path].flatMap { $0.size == found.size && $0.modified == found.modified ? $0 : nil }
                    // A transcript can vanish mid-scan; skip it rather than fail the whole list.
                    guard let summary = hit?.summary ?? (try? TranscriptReader.summarize(found.url)) else { return nil }
                    let side = folderSize(paths.sideFolder(found.id, in: found.folder))
                    let session = Session(sessionID: found.id, projectFolder: found.folder, summary: summary, location: .local,
                                          size: found.size + side, lastUsed: found.modified,
                                          isRunning: running.contains(found.id.lowercased()), manifest: manifests[Session.key(found.id, in: found.folder)])
                    return (session, CacheEntry(size: found.size, modified: found.modified, summary: summary))
                }
            }
            return try await group.reduce(into: [(Session, CacheEntry)]()) { all, item in item.map { all.append($0) } }
        }
        saveCache(Dictionary(local.map { (paths.transcript($0.0.sessionID, in: $0.0.projectFolder).path, $0.1) }, uniquingKeysWith: { $1 }))

        let localIDs = Set(local.map(\.0.id))
        let archived = manifests.values.filter { !localIDs.contains($0.key) }.map {
            Session(sessionID: $0.sessionID, projectFolder: $0.projectFolder, summary: $0.summary, location: .cloud,
                    size: 0, lastUsed: $0.lastUsed, isRunning: false, manifest: $0)
        }
        return local.map(\.0) + archived
    }

    private func transcripts() throws -> [Found] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        return try FileManager.default.contentsOfDirectory(at: paths.projects, includingPropertiesForKeys: nil)
            .flatMap { folder -> [Found] in
                let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
                return files.compactMap { url in
                    let id = url.deletingPathExtension().lastPathComponent
                    guard url.pathExtension == "jsonl", ArchivePaths.isSessionID(id),
                          let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
                    return Found(id: id, folder: folder.lastPathComponent, url: url,
                                 size: Int64(values.fileSize ?? 0), modified: values.contentModificationDate ?? .distantPast)
                }
            }
    }

    private func loadCache() -> [String: CacheEntry] {
        (try? JSONDecoder().decode([String: CacheEntry].self, from: Data(contentsOf: paths.summaryCache))) ?? [:]
    }

    private func saveCache(_ cache: [String: CacheEntry]) {
        // Only a speed-up: if it cannot be written, the next scan is slower but still correct.
        try? FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        try? JSONEncoder().encode(cache).write(to: paths.summaryCache, options: .atomic)
    }
}

private func folderSize(_ folder: URL) -> Int64 {
    guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
    return items.reduce(0) { total, item in
        total + Int64((try? (item as? URL)?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
