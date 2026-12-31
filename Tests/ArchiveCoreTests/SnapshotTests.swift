import AppKit
import SwiftUI
import Testing
@testable import ArchiveCore
@testable import SessionArchive

/// Renders screens to PNG for a visual check: `SNAPSHOTS=/some/folder swift test --filter Snapshot`
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SNAPSHOTS"] != nil)) struct SnapshotTests {
    private func save(_ view: some View, _ name: String, _ size: CGSize, dark: Bool = false) async throws {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        try await Task.sleep(for: .milliseconds(400))
        let content = window.contentView!
        let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: bitmap)
        let folder = URL(filePath: ProcessInfo.processInfo.environment["SNAPSHOTS"]!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
    }

    @Test func screens() async throws {
        let box = try Sandbox()
        for _ in 0..<5 { try box.addSession() }
        let model = box.model()
        await model.start()
        let ids = model.sessions.map(\.id)
        model.run(.archive, on: [model.sessions[0]])
        while model.phases[ids[0]] != nil { try await Task.sleep(for: .milliseconds(20)) }
        box.cloud.uploadError = ArchiveError.cloud("not enough storage in your account.")
        model.run(.archive, on: model.sessions.filter { $0.id == ids[1] })
        while model.phases[ids[1]] != nil { try await Task.sleep(for: .milliseconds(20)) }
        box.cloud.uploadError = nil
        box.cloud.stall = true
        model.run(.archive, on: model.sessions.filter { $0.id == ids[2] || $0.id == ids[3] })
        model.selection = [ids[4]]
        try await Task.sleep(for: .seconds(1))
        // Only for show, and only once every archive is written: this is the real iCloud folder.
        await model.setLocation(CloudProvider.iCloud.defaultFolder)
        model.selection = [ids[4]]
        try await save(ContentView(model: model), "main-light", CGSize(width: 1080, height: 900))
        try await save(ContentView(model: model), "main-dark", CGSize(width: 1080, height: 900), dark: true)
        try await save(LocationSheet(model: model), "location", CGSize(width: 580, height: 580))
        model.cancel(ids[3])
        model.cancel(ids[2])
        while !model.phases.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// The picture in the README: `docs/screenshot.png`
    @Test func readme() async throws {
        let box = try Sandbox(root: URL(filePath: "/Users/Shared/Demo"))
        defer { try? FileManager.default.removeItem(at: box.root) }
        let examples = [
            ("Portfolio website redesign", "Make my portfolio look modern and load faster on phones", 5_200_000, 26.0),
            ("Summer trip video", "Cut these clips into a two minute film with music", 3_900_000, 9),
            ("Recipe box app", "Build an app that saves recipes from photos of my cookbooks", 2_600_000, 3),
            ("Budget spreadsheet cleanup", "Find the duplicate rows and explain the odd totals", 1_100_000, 48),
        ]
        for (title, prompt, bytes, days) in examples {
            try box.addSession(age: days * 86_400, title: title, prompt: prompt, bytes: bytes)
        }
        let model = box.model()
        await model.start()
        model.run(.archive, on: model.sessions.filter { $0.title == examples[1].0 || $0.title == examples[3].0 })
        while !model.phases.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        // Only for show, and only once every archive is written: this is the real iCloud folder.
        await model.setLocation(CloudProvider.iCloud.defaultFolder)
        model.selection = Set(model.sessions.filter { $0.title == examples[0].0 }.map(\.id))
        try await save(ContentView(model: model), "screenshot", CGSize(width: 1080, height: 760))
    }
}
