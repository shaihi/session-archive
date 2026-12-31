import Combine
import Observation
import Sparkle
import SwiftUI

/// Finds and installs new versions from the project's GitHub releases.
@MainActor @Observable
final class Updates: NSObject, SPUUpdaterDelegate {
    private(set) var canCheck = false
    private var automatic = false
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var changes: Set<AnyCancellable> = []
    @ObservationIgnored private let model: AppModel

    /// Copies built from source have no address to look at, so they never check.
    static func isReleased(_ info: [String: Any]?) -> Bool {
        info?["SUFeedURL"] is String && info?["SUPublicEDKey"] is String
    }

    init(model: AppModel, info: [String: Any]? = Bundle.main.infoDictionary) {
        self.model = model
        super.init()
        guard Self.isReleased(info) else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).sink { [weak self] in self?.canCheck = $0 }.store(in: &changes)
        updater.publisher(for: \.automaticallyChecksForUpdates).sink { [weak self] in self?.automatic = $0 }.store(in: &changes)
    }

    var isAvailable: Bool { controller != nil }

    /// On whenever the app contacts GitHub by itself. Sparkle remembers this, so set it only when the user changes it.
    var isAutomatic: Bool {
        get { automatic }
        set {
            controller?.updater.automaticallyChecksForUpdates = newValue
            controller?.updater.automaticallyDownloadsUpdates = newValue
        }
    }

    func check() { controller?.updater.checkForUpdates() }

    /// The restart waits until every conversation has been moved.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard model.isMoving else { return false }
        model.whenIdle(installHandler)
        return true
    }
}

struct UpdateCommands: View {
    @Bindable var updates: Updates

    var body: some View {
        if updates.isAvailable {
            Button("Check for Updates…") { updates.check() }.disabled(!updates.canCheck)
            Toggle("Update Automatically", isOn: $updates.isAutomatic)
        }
    }
}
