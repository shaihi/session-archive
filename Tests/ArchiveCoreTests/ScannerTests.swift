import Foundation
import Testing
@testable import ArchiveCore

@Suite struct ScannerTests {
    private func summary(_ lines: [String]) throws -> TranscriptSummary {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(lines.joined(separator: "\n").utf8).write(to: url)
        return try TranscriptReader.summarize(url)
    }

    @Test func prefersReadableTitlesAndSkipsNoise() throws {
        let result = try summary([
            #"{"type":"user","isMeta":true,"message":{"content":"meta"}}"#, "", "not json",
            #"{"type":"user","message":{"content":"<command-name>/clear</command-name>"}}"#,
            #"{"type":"user","cwd":"/x/app","message":{"content":[{"type":"text","text":"<system-reminder>hi</system-reminder>Fix   the\nlogin"}]}}"#,
            #"{"type":"custom-title","customTitle":"fix-the-logi"}"#,
            #"{"type":"ai-title","aiTitle":"Fix the login bug"}"#,
        ])
        #expect(result == TranscriptSummary(title: "Fix the login bug", firstPrompt: "Fix the login", workingDirectory: "/x/app"))
    }

    @Test func fallsBackToPromptThenPlaceholder() throws {
        #expect(try summary([#"{"type":"user","message":{"content":"Hello there"}}"#]).title == "Hello there")
        #expect(try summary([]).title == "Untitled session")
    }

    @Test func findsTitleAtTheEndOfALargeTranscript() throws {
        let filler = #"{"type":"x","d":"\#(String(repeating: "a", count: 1 << 20))"}"#
        let result = try summary([#"{"type":"user","cwd":"/a","message":{"content":"Start"}}"#]
            + Array(repeating: filler, count: 12) + [#"{"type":"ai-title","aiTitle":"Late title"}"#])
        #expect(result.title == "Late title" && result.firstPrompt == "Start")
    }

    @Test func ignoresFilesThatAreNotSessionsAndListsCloudManifestsWithoutLocalCopies() async throws {
        let box = try Sandbox()
        let id = try box.addSession()
        try Data("{}".utf8).write(to: box.paths.projects.appending(path: "\(Sandbox.folder)/agent-abc.jsonl"))
        #expect(try await SessionScanner(paths: box.paths).scan().map(\.sessionID) == [id])
        try await box.archiver.archive(box.session(id)) { _ in }
        try FileManager.default.removeItem(at: box.paths.support)
        #expect(try await box.session(id).location == .cloud)
    }

    @Test func zstdHandlesEmptyAndLargeInput() throws {
        for size in [0, 1, 5_000_000] {
            let input = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })
            var packed = Data(), unpacked = Data()
            var pieces: [Data] = input.isEmpty ? [] : [input]
            try Zstd.compress(from: { pieces.popLast() }, to: { packed.append($0) })
            pieces = [packed]
            try Zstd.decompress(from: { pieces.popLast() }, to: { unpacked.append($0) })
            #expect(unpacked == input)
        }
    }
}
