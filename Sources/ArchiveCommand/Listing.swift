import ArchiveCore
import Foundation

enum Listing {
    private static let shortID = 8

    static func table(_ sessions: [Session], width: Int?) -> [String] {
        let rows = [["ID", "SIZE", "LAST USED", "WHERE", "TITLE"]] + sessions.map { session in
            [String(session.sessionID.prefix(shortID)), session.displaySize.formatted(.byteCount(style: .file)),
             session.lastUsed.formatted(.iso8601.year().month().day()), place(session), session.title.plain]
        }
        let widths = (0..<4).map { column in rows.map { $0[column].count }.max() ?? 0 }
        return rows.map { row in
            let columns = zip(row, widths).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }
            let line = (columns + [row[4]]).joined(separator: "  ")
            return width.map { String(line.prefix($0)) } ?? line
        }
    }

    private static func place(_ session: Session) -> String {
        switch session.location {
        case .local: session.isRunning ? "Mac, in use" : "Mac"
        case .cloud: session.cloudName ?? "Cloud"
        }
    }

    static func json(_ sessions: [Session]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(sessions.map(Row.init)), as: UTF8.self)
    }

    private struct Row: Encodable {
        let sessionID, title, firstMessage, projectFolder, location: String
        let project, savedCopy: String?
        let size: Int64
        let lastUsed: Date
        let inUse: Bool

        init(_ session: Session) {
            sessionID = session.sessionID
            title = session.title
            firstMessage = session.summary.firstPrompt
            projectFolder = session.projectFolder
            project = session.summary.workingDirectory
            location = session.location == .local ? "mac" : "cloud"
            savedCopy = session.manifest?.archiveURL.path
            size = session.displaySize
            lastUsed = session.lastUsed
            inUse = session.isRunning
        }
    }
}
