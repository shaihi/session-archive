import Foundation

/// The cloud folder new archives go to, shared by the app and the command.
/// `UserDefaults` is safe to use from any thread.
public struct SaveLocation: @unchecked Sendable {
    static let key = "cloudFolder"
    private let defaults: UserDefaults

    public init(_ defaults: UserDefaults) { self.defaults = defaults }

    /// Nil until the user has chosen.
    public var folder: URL? { defaults.string(forKey: Self.key).map { URL(filePath: $0) } }

    public func choose(_ folder: URL) {
        defaults.set(folder.resolvingSymlinksInPath().path, forKey: Self.key)
    }
}
