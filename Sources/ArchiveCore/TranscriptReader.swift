import Foundation

/// Extracts a title and first prompt without reading whole transcripts, which can exceed 600 MB.
enum TranscriptReader {
    private static let headLimit = 8 << 20
    private static let tailLimit = 2 << 20
    private static let titleLineLimit = 4096
    private static let promptLimit = 600

    static func summarize(_ url: URL) throws -> TranscriptSummary {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var scan = Scan()

        let head = try file.read(upToCount: headLimit) ?? Data()
        for line in head.split(separator: UInt8(ascii: "\n")) { scan.read(line) }

        let size = try file.seekToEnd()
        if size > UInt64(headLimit) {
            try file.seek(toOffset: max(UInt64(headLimit), size - min(size, UInt64(tailLimit))))
            let tail = try file.readToEnd() ?? Data()
            for line in tail.split(separator: UInt8(ascii: "\n")) { scan.read(line) }
        }
        return scan.summary
    }

    private struct Scan {
        var custom: String?, generated: String?, agent: String?, prompt: String?, cwd: String?

        mutating func read(_ line: Data) {
            // Titles sit in short records; long lines only matter until the first prompt is known.
            guard line.count < titleLineLimit || prompt == nil || cwd == nil,
                  let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
            cwd = cwd ?? record["cwd"] as? String
            switch record["type"] as? String {
            case "custom-title": custom = record["customTitle"] as? String ?? custom
            case "ai-title": generated = record["aiTitle"] as? String ?? generated
            case "agent-name": agent = record["agentName"] as? String ?? agent
            case "user" where prompt == nil && record["isMeta"] as? Bool != true: prompt = Self.prompt(in: record)
            default: break
            }
        }

        var summary: TranscriptSummary {
            // Machine-made slugs ("fix-the-thing-tha") are a last resort behind readable titles.
            let titles = [custom, generated, agent].compactMap { $0 }.filter { !$0.isEmpty }
            let title = titles.first { $0.contains(" ") } ?? titles.first
            return TranscriptSummary(title: title ?? prompt.map { String($0.prefix(80)) } ?? "Untitled session",
                                     firstPrompt: prompt ?? "", workingDirectory: cwd)
        }

        private static func prompt(in record: [String: Any]) -> String? {
            let content = (record["message"] as? [String: Any])?["content"]
            let texts = (content as? String).map { [$0] }
                ?? (content as? [[String: Any]])?.filter { $0["type"] as? String == "text" }
                    .compactMap { $0["text"] as? String } ?? []
            return texts.lazy.compactMap(clean).first
        }

        private static func clean(_ text: String) -> String? {
            let flat = text.replacing(/<system-reminder>[\s\S]*?<\/system-reminder>/, with: "")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let noise = ["<", "[Image:", "Caveat:", "[Request interrupted"]
            guard !flat.isEmpty, !noise.contains(where: flat.hasPrefix) else { return nil }
            return String(flat.prefix(promptLimit))
        }
    }
}
