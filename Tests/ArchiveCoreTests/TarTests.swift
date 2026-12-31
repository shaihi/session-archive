import Foundation
import Testing
@testable import ArchiveCore

@Suite struct TarTests {
    /// `tar` stops reading at the end marker and may quit before the padding after it is written.
    @Test func unpackingSucceedsWhenTarQuitsBeforeThePaddingIsWritten() throws {
        let box = try Sandbox()
        let folder = box.root.appending(path: "in"), out = box.root.appending(path: "out")
        for url in [folder, out] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        try Data("hello".utf8).write(to: folder.appending(path: "a.txt"))
        let packed = box.root.appending(path: "packed"), padded = box.root.appending(path: "padded")
        try Tar.pack(["a.txt"], in: folder, to: packed, totalBytes: 5) { _ in }

        var tar = Data()
        var source: Data? = try Data(contentsOf: packed)
        try Zstd.decompress(from: { defer { source = nil }; return source }, to: { tar.append($0) })
        source = tar + Data(count: 20_000_000)
        var compressed = Data()
        try Zstd.compress(from: { defer { source = nil }; return source }, to: { compressed.append($0) })
        try compressed.write(to: padded)

        try Tar.unpack(padded, into: out) { _ in }
        #expect(try String(contentsOf: out.appending(path: "a.txt"), encoding: .utf8) == "hello")
    }

    @Test func aDamagedArchiveStillFails() throws {
        let box = try Sandbox()
        let bad = box.root.appending(path: "bad"), out = box.root.appending(path: "out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var source: Data? = Data((0..<3_000_000).map { _ in UInt8.random(in: 1...255) })
        var compressed = Data()
        try Zstd.compress(from: { defer { source = nil }; return source }, to: { compressed.append($0) })
        try compressed.write(to: bad)
        #expect(throws: ArchiveError.self) { try Tar.unpack(bad, into: out) { _ in } }
    }
}
