import Foundation

/// Moves sessions between this Mac and the cloud. The local copy is deleted only after the archive
/// has been unpacked and compared byte for byte, uploaded, and released by the cloud drive.
public struct Archiver: Sendable {
    public typealias Progress = @Sendable (Phase) -> Void

    let paths: ArchivePaths
    let cloud: any CloudDrive

    public init(paths: ArchivePaths, cloud: any CloudDrive) {
        self.paths = paths
        self.cloud = cloud
    }

    // MARK: Archive

    public func archive(_ session: Session, progress: @escaping Progress) async throws {
        try ArchivePaths.validate(id: session.sessionID, folder: session.projectFolder)
        try await SessionLock.hold(session.sessionID, in: paths) { try await moveToCloud(session, progress: progress) }
    }

    private func moveToCloud(_ session: Session, progress: @escaping Progress) async throws {
        progress(.checking)
        try cloud.checkAvailable(paths.cloud)
        let transcript = paths.transcript(session.sessionID, in: session.projectFolder)
        guard FileManager.default.fileExists(atPath: transcript.path) else { throw ArchiveError.notOnThisMac }
        let live = LiveSessions(directory: paths.liveSessions)
        try live.requireIdle(id: session.sessionID, transcript: transcript)

        let project = transcript.deletingLastPathComponent()
        let before = try Inventory.stamps(id: session.sessionID, in: project)
        let files = try Inventory.records(id: session.sessionID, in: project)
        let manifest = try reusable(session.manifest, for: files)
            ?? store(session, files: files, project: project, progress: progress)

        progress(.uploading(nil))
        try await cloud.waitUntilUploaded(manifest.archiveURL) { progress(.uploading($0)) }
        try await cloud.waitUntilUploaded(manifest.manifestURL) { _ in }
        // Drives only release a file their server holds, so this doubles as proof of the upload.
        try await cloud.evict(manifest.archiveURL, afterUpload: true)

        progress(.removing)
        try ManifestStore(paths: paths).saveLocal(manifest)
        try live.requireIdle(id: session.sessionID, transcript: transcript)
        guard try Inventory.stamps(id: session.sessionID, in: project) == before else { throw ArchiveError.changedDuringArchive }
        try Task.checkCancellation()
        try Inventory.roots(id: session.sessionID, in: project).forEach {
            try FileManager.default.removeItem(at: project.appending(path: $0))
        }
    }

    /// An unchanged session that was restored earlier (or whose upload was interrupted) needs no new archive.
    private func reusable(_ manifest: Manifest?, for files: [FileRecord]) -> Manifest? {
        guard let manifest, manifest.root == paths.cloud.path,
              manifest.files.map({ [$0.path, $0.sha256] }) == files.map({ [$0.path, $0.sha256] }),
              let size = try? FileManager.default.attributesOfItem(atPath: manifest.archiveURL.path)[.size] as? Int64,
              size == manifest.archiveSize,
              FileManager.default.fileExists(atPath: manifest.manifestURL.path)
        else { return nil }
        return manifest
    }

    private func store(_ session: Session, files: [FileRecord], project: URL, progress: Progress) throws -> Manifest {
        let total = files.reduce(0) { $0 + $1.size }
        // Worst case: an incompressible archive plus the unpacked copy used to verify it.
        try requireSpace(total * 2)
        return try withStaging { staging in
            let packed = staging.appending(path: "archive")
            try Tar.pack(Inventory.roots(id: session.sessionID, in: project), in: project, to: packed,
                         totalBytes: total) { progress(.compressing($0)) }

            progress(.verifying)
            let check = staging.appending(path: "check")
            try FileManager.default.createDirectory(at: check, withIntermediateDirectories: false)
            try Tar.unpack(packed, into: check) { _ in }
            try Inventory.verify(files, id: session.sessionID, in: check)

            // A fresh name per archive, so iCloud can never report an older upload's status for it.
            let stem = "\(session.sessionID).\(UUID().uuidString.prefix(8).lowercased())"
            let size = try FileManager.default.attributesOfItem(atPath: packed.path)[.size] as? Int64 ?? 0
            let manifest = Manifest(sessionID: session.sessionID, projectFolder: session.projectFolder, summary: session.summary,
                                    files: files, archiveName: stem + ArchivePaths.archiveSuffix,
                                    archiveSize: size, archivedAt: .now, root: paths.cloud.path)
            let destination = manifest.archiveURL
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: packed, to: destination)
            try ManifestStore(paths: paths).write(manifest, to: manifest.manifestURL)
            return manifest
        }
    }

    // MARK: Restore

    public func restore(_ session: Session, progress: @escaping Progress) async throws {
        try ArchivePaths.validate(id: session.sessionID, folder: session.projectFolder)
        try await SessionLock.hold(session.sessionID, in: paths) { try await bringBack(session, progress: progress) }
    }

    private func bringBack(_ session: Session, progress: @escaping Progress) async throws {
        // The list may be older than the last move, which another window or the command can have made.
        guard let manifest = ManifestStore(paths: paths).all()[session.id] ?? session.manifest else { throw ArchiveError.missingArchive }
        progress(.checking)
        try cloud.checkAvailable(URL(filePath: manifest.root))
        let archive = manifest.archiveURL
        guard FileManager.default.fileExists(atPath: archive.path) else { throw ArchiveError.missingArchive }
        try requireFree(manifest)
        try requireSpace(manifest.originalSize + manifest.archiveSize)

        progress(.downloading(nil))
        try await cloud.download(archive) { progress(.downloading($0)) }
        try withStaging { staging in
            try Tar.unpack(archive, into: staging) { progress(.unpacking($0)) }
            progress(.verifying)
            try Inventory.verify(manifest.files, id: manifest.sessionID, in: staging)
            try requireFree(manifest)
            try markAsUsed(manifest, in: staging)
            try place(manifest, from: staging)
        }
        try ManifestStore(paths: paths).saveLocal(manifest)
        // The session is back; failing to free the cached archive only costs disk space.
        try? await cloud.evict(archive, afterUpload: false)
    }

    /// Claude deletes conversations by file date, by default after 30 days, so an old one must not come back looking old.
    /// Dated just past the quiet period, so it can be moved to the cloud again at once.
    private func markAsUsed(_ manifest: Manifest, in staging: URL) throws {
        let date = Date.now.addingTimeInterval(-LiveSessions.quietPeriod - 1)
        for file in manifest.files {
            let path = staging.appending(path: file.path).path
            guard (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == nil else { continue }
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
        }
    }

    private func place(_ manifest: Manifest, from staging: URL) throws {
        let project = paths.projects.appending(path: manifest.projectFolder)
        let side = paths.sideFolder(manifest.sessionID, in: manifest.projectFolder)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: side.path) { try FileManager.default.removeItem(at: side) }
        // Transcript last: once it exists, the session counts as restored.
        for name in Inventory.roots(id: manifest.sessionID, in: staging).reversed() {
            try FileManager.default.moveItem(at: staging.appending(path: name), to: project.appending(path: name))
        }
    }

    /// Refuses to overwrite anything that is not an identical leftover of this same session.
    private func requireFree(_ manifest: Manifest) throws {
        let transcript = paths.transcript(manifest.sessionID, in: manifest.projectFolder)
        if FileManager.default.fileExists(atPath: transcript.path) { throw ArchiveError.alreadyLocal }
        let known = Set(manifest.files.map { [$0.path, $0.sha256] })
        let leftovers = try Inventory.records(id: manifest.sessionID, in: transcript.deletingLastPathComponent())
        guard leftovers.allSatisfy({ known.contains([$0.path, $0.sha256]) }) else {
            throw ArchiveError.sideFolderConflict(paths.sideFolder(manifest.sessionID, in: manifest.projectFolder).path)
        }
    }

    // MARK: Helpers

    private func requireSpace(_ needed: Int64) throws {
        let free = freeSpace(at: paths.projects)
        if free < needed { throw ArchiveError.notEnoughSpace(needed: needed, free: free) }
    }

    private func withStaging<T>(_ body: (URL) throws -> T) throws -> T {
        let folder = paths.staging.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try body(folder)
    }

    /// Clears temporary files left by a crash. Recent ones are kept in case another copy of the app is working.
    public func cleanUp() {
        let leftovers = (try? FileManager.default.contentsOfDirectory(
            at: paths.staging, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for folder in leftovers {
            guard let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  Date.now.timeIntervalSince(created) > 86_400 else { continue }
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
