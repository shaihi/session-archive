import Foundation

public enum SessionOrder: String, CaseIterable, Sendable { case size, recent, name }

extension Session {
    /// Archived sessions sort by the space they would take if restored.
    public var displaySize: Int64 { location == .cloud ? manifest?.originalSize ?? 0 : size }

    /// Some titles are stored as "fix-the-login-page"; show those as ordinary words.
    public var title: String {
        let raw = summary.title
        guard !raw.contains(" "), raw.contains("-") else { return raw }
        let words = raw.replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    public var cloudName: String? { manifest.flatMap { CloudProvider.containing(URL(filePath: $0.root))?.name } }

    public func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || [sessionID, title, summary.title, summary.firstPrompt, summary.workingDirectory ?? projectFolder]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

extension Sequence<Session> {
    public func sorted(by order: SessionOrder) -> [Session] {
        sorted { a, b in
            switch order {
            case .size: a.displaySize > b.displaySize
            case .recent: a.lastUsed > b.lastUsed
            case .name: a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        }
    }
}
