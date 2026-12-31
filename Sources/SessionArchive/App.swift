import ArchiveCore
import SwiftUI

@main
struct SessionArchiveApp: App {
    @State private var model = AppModel(paths: .standard, cloud: SystemCloudDrive())

    var body: some Scene {
        Window("Session Archive", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 820, minHeight: 560)
                .task { await model.start() }
        }
        .defaultSize(width: 1080, height: 780)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Refresh") { Task { await model.refresh() } }.keyboardShortcut("r")
            }
        }
    }
}
