import ArchiveCore
import SwiftUI

@main
struct SessionArchiveApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: AppModel
    @State private var updates: Updates

    init() {
        let model = AppModel(paths: .standard, cloud: SystemCloudDrive())
        _model = State(initialValue: model)
        _updates = State(initialValue: Updates(model: model))
    }

    var body: some Scene {
        Window("Session Archive", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 820, minHeight: 560)
                .task {
                    delegate.model = model
                    await model.start()
                }
        }
        .defaultSize(width: 1080, height: 780)
        .commands {
            CommandGroup(after: .appInfo) { UpdateCommands(updates: updates) }
            CommandGroup(after: .toolbar) {
                Button("Refresh") { Task { await model.refresh() } }.keyboardShortcut("r")
            }
        }
    }
}

/// Lets a running move stop cleanly before the app quits, also when an update restarts it.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?
    var reply: () -> Void = { NSApp.reply(toApplicationShouldTerminate: true) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.isMoving else { return .terminateNow }
        model.whenIdle(reply)
        model.cancelAll()
        return .terminateLater
    }
}
