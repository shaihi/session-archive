import ArchiveCore
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    enum Filter: String, CaseIterable { case all = "All", local = "On this Mac", cloud = "In the cloud" }
    enum Action { case archive, restore }

    private(set) var sessions: [Session] = []
    private(set) var phases: [Session.ID: Phase] = [:]
    private(set) var failures: [Session.ID: String] = [:]
    private(set) var scanError: String?

    var filter = Filter.all
    var search = ""
    var order = SessionOrder.size
    var isChoosingLocation = false
    var selection: Set<Session.ID> = []

    /// Where new archives go. Nil until the user has chosen; earlier archives stay where they are.
    private(set) var location: URL?
    private(set) var paths: ArchivePaths
    private let cloud: any CloudDrive
    private let saved: SaveLocation
    private var queue: [(action: Action, session: Session)] = []
    private var current: (id: Session.ID, task: Task<Void, Never>)?
    private var scan: Task<Void, Never>?
    private var afterMoves: [() -> Void] = []

    init(paths: ArchivePaths, cloud: any CloudDrive, defaults: UserDefaults = .standard) {
        self.cloud = cloud
        saved = SaveLocation(defaults)
        self.paths = paths
        readLocation()
    }

    private var archiver: Archiver { Archiver(paths: paths, cloud: cloud) }

    func setLocation(_ folder: URL) async {
        saved.choose(folder)
        readLocation()
        await scan?.value
        await refresh()     // the new folder may already hold archives, for example from another Mac
    }

    private func readLocation() {
        guard let folder = saved.folder, folder != location else { return }
        location = folder
        paths = paths.saving(to: folder)
    }

    var visible: [Session] {
        sessions.filter { session in
            switch filter {
            case .all: true
            case .local: session.location == .local
            case .cloud: session.location == .cloud
            }
        }
        .filter { $0.matches(search) }
        .sorted(by: order)
    }

    var selected: [Session] { sessions.filter { selection.contains($0.id) } }
    var localSize: Int64 { sessions.reduce(0) { $0 + $1.size } }
    var freedSize: Int64 { sessions.filter { $0.location == .cloud }.reduce(0) { $0 + ($1.manifest?.originalSize ?? 0) } }

    /// The drive's name, when it can't tell how much of an upload is done.
    var uploadsWithoutProgress: String? {
        guard let location, let drive = CloudProvider.containing(location), !drive.reportsUploadProgress else { return nil }
        return drive.name
    }

    var isScanning: Bool { scan != nil }
    var isMoving: Bool { current != nil || !queue.isEmpty }

    /// Runs `work` once: now, or as soon as the last waiting move has ended.
    func whenIdle(_ work: @escaping () -> Void) {
        afterMoves.append(work)
        if !isMoving { runAfterMoves() }
    }

    private func runAfterMoves() {
        let waiting = afterMoves
        afterMoves = []
        waiting.forEach { $0() }
    }

    func start() async {
        guard sessions.isEmpty, current == nil else { return }
        isChoosingLocation = location == nil
        archiver.cleanUp()
        await refresh()
    }

    /// Joins a scan that is already running instead of starting another.
    func refresh() async {
        if let scan { return await scan.value }
        let task = Task { await load() }
        scan = task
        await task.value
    }

    private func load() async {
        defer { scan = nil }
        readLocation()     // the command can change it while the app is open
        do {
            let scanner = SessionScanner(paths: paths)
            sessions = try await Task.detached { try await scanner.scan() }.value
            scanError = nil
        } catch {
            scanError = error.localizedDescription
        }
    }

    func can(_ action: Action, _ session: Session) -> Bool {
        guard phases[session.id] == nil else { return false }
        switch action {
        case .archive: return session.location == .local && !session.isRunning
        case .restore: return session.location == .cloud
        }
    }

    /// Jobs run one at a time, in the order they were clicked.
    func run(_ action: Action, on sessions: [Session]) {
        if action == .archive && location == nil {
            isChoosingLocation = true
            return
        }
        selection = []
        for session in sessions where can(action, session) {
            failures[session.id] = nil
            phases[session.id] = .waiting
            queue.append((action, session))
        }
        startNext()
    }

    func cancel(_ id: Session.ID) {
        if current?.id == id { current?.task.cancel(); return }
        queue.removeAll { $0.session.id == id }
        phases[id] = nil
    }

    func cancelAll() {
        for job in queue { cancel(job.session.id) }
        current?.task.cancel()
    }

    private func startNext() {
        guard current == nil, !queue.isEmpty else { return }
        let job = queue.removeFirst()
        let task = Task {
            await perform(job.action, job.session)
            current = nil
            phases[job.session.id] = nil
            startNext()
            if !isMoving { runAfterMoves() }
        }
        current = (job.session.id, task)
    }

    private func perform(_ action: Action, _ session: Session) async {
        let id = session.id
        readLocation()
        let archiver = archiver
        let report: Archiver.Progress = { [weak self] phase in
            Task { @MainActor in
                // A late update must not bring back a row that has already finished.
                if self?.current?.id == id { self?.phases[id] = phase }
            }
        }
        do {
            try Task.checkCancellation()
            // `archive` and `restore` are nonisolated async, so the heavy work stays off the main thread.
            switch action {
            case .archive: try await archiver.archive(session, progress: report)
            case .restore: try await archiver.restore(session, progress: report)
            }
        } catch is CancellationError {
            // Cancelled by the user; the session stays where it was.
        } catch {
            failures[id] = error.localizedDescription
        }
        // Let any scan that began before the job ended finish, then read the new state.
        await scan?.value
        await refresh()
    }
}
