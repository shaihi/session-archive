import Foundation

/// Manifests live next to each archive in the cloud, with a local copy so listing works offline.
struct ManifestStore: Sendable {
    let paths: ArchivePaths

    /// Newest manifest per session, by `Session.id`. Older archives are never deleted: they may hold the only copy.
    /// Cloud manifests are read only when no local copy leads to its archive, as after the save folder was moved or renamed.
    func all() -> [String: Manifest] {
        let local = files(in: paths.manifests).compactMap(read)
        let known = Set(local.filter(hasArchive).map(\.manifestName))
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: paths.cloud, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let remote = folders.flatMap(files).filter { !known.contains($0.lastPathComponent) }
        // Cloud first: of two copies of one manifest, that is the one with the current folder.
        return (remote.compactMap(readRemote) + local).reduce(into: [:]) { newest, manifest in
            if let other = newest[manifest.key], other.archivedAt >= manifest.archivedAt { return }
            newest[manifest.key] = manifest
        }
    }

    func saveLocal(_ manifest: Manifest) throws {
        try FileManager.default.createDirectory(at: paths.manifests, withIntermediateDirectories: true)
        try write(manifest, to: paths.manifests.appending(path: manifest.manifestName))
    }

    func write(_ manifest: Manifest, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: url, options: .atomic)
    }

    /// The archive sits beside its manifest, wherever that folder is on this Mac.
    private func readRemote(_ url: URL) -> Manifest? {
        guard var manifest = read(url) else {
            // Not downloaded yet, for example on a new Mac: ask for it, and the next refresh lists it.
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            return nil
        }
        manifest.root = paths.cloud.path
        // Remembered, so it stays listed after another save folder is chosen.
        if hasArchive(manifest) { try? saveLocal(manifest) }
        return manifest
    }

    private func hasArchive(_ manifest: Manifest) -> Bool {
        FileManager.default.fileExists(atPath: manifest.archiveURL.path)
    }

    private func read(_ url: URL) -> Manifest? {
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              (try? ArchivePaths.validate(id: manifest.sessionID, folder: manifest.projectFolder)) != nil,
              !manifest.archiveName.contains("/"), manifest.archiveName.hasPrefix(manifest.sessionID),
              manifest.archiveName.hasSuffix(ArchivePaths.archiveSuffix) else { return nil }
        return manifest
    }

    private func files(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }
}
