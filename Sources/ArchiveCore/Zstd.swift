import Foundation
import libzstd

/// Streaming zstd. A 128 MB window catches the images that transcripts repeat many times,
/// and is the largest window the plain `zstd -d` command accepts without extra flags.
enum Zstd {
    static let level: Int32 = 10
    static let windowLog: Int32 = 27

    typealias Source = () throws -> Data?          // nil or empty means end of input
    typealias Sink = (Data) throws -> Void

    static func compress(from source: Source, to sink: Sink) throws {
        guard let context = ZSTD_createCCtx() else { throw ArchiveError.codec("out of memory") }
        defer { ZSTD_freeCCtx(context) }
        try check(ZSTD_CCtx_setParameter(context, ZSTD_c_compressionLevel, level))
        try check(ZSTD_CCtx_setParameter(context, ZSTD_c_enableLongDistanceMatching, 1))
        try check(ZSTD_CCtx_setParameter(context, ZSTD_c_windowLog, windowLog))
        try check(ZSTD_CCtx_setParameter(context, ZSTD_c_checksumFlag, 1))

        var output = [UInt8](repeating: 0, count: ZSTD_CStreamOutSize())
        while true {
            try Task.checkCancellation()
            let chunk = try source() ?? Data()
            let mode = chunk.isEmpty ? ZSTD_e_end : ZSTD_e_continue
            try chunk.withUnsafeBytes { raw in
                var input = ZSTD_inBuffer(src: raw.baseAddress, size: raw.count, pos: 0)
                var finished = false
                while !finished {
                    let (remaining, produced) = output.withUnsafeMutableBytes { buffer in
                        var out = ZSTD_outBuffer(dst: buffer.baseAddress, size: buffer.count, pos: 0)
                        return (ZSTD_compressStream2(context, &out, &input, mode), out.pos)
                    }
                    try check(remaining)
                    if produced > 0 { try sink(Data(output[0..<produced])) }
                    finished = chunk.isEmpty ? remaining == 0 : input.pos == input.size
                }
            }
            if chunk.isEmpty { return }
        }
    }

    static func decompress(from source: Source, to sink: Sink) throws {
        guard let context = ZSTD_createDCtx() else { throw ArchiveError.codec("out of memory") }
        defer { ZSTD_freeDCtx(context) }
        try check(ZSTD_DCtx_setParameter(context, ZSTD_d_windowLogMax, windowLog))

        var output = [UInt8](repeating: 0, count: ZSTD_DStreamOutSize())
        var pending = 1     // zero once a frame is complete
        while let chunk = try source(), !chunk.isEmpty {
            try Task.checkCancellation()
            try chunk.withUnsafeBytes { raw in
                var input = ZSTD_inBuffer(src: raw.baseAddress, size: raw.count, pos: 0)
                var outputFull = false
                while input.pos < input.size || outputFull {
                    let (result, produced) = output.withUnsafeMutableBytes { buffer in
                        var out = ZSTD_outBuffer(dst: buffer.baseAddress, size: buffer.count, pos: 0)
                        return (ZSTD_decompressStream(context, &out, &input), out.pos)
                    }
                    try check(result)
                    pending = result
                    outputFull = produced == output.count
                    if produced > 0 { try sink(Data(output[0..<produced])) }
                    if result == 0 && input.pos == input.size { break }
                }
            }
        }
        guard pending == 0 else { throw ArchiveError.codec("the archive is incomplete") }
    }

    private static func check(_ code: Int) throws {
        if ZSTD_isError(code) != 0 { throw ArchiveError.codec(String(cString: ZSTD_getErrorName(code))) }
    }
}
