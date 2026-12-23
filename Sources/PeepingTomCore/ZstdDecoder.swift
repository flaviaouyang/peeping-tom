import Foundation
import libzstd

/// Decompresses zstd data within a fixed amount of memory.
enum ZstdDecoder {
    /// The largest window HTTP allows zstd, 8 MB as a power of 2 (RFC 9659).
    private static let maxWindowLog: Int32 = 23

    /// Decompresses whole zstd data.
    ///
    /// - Parameters:
    ///   - data: The compressed data.
    ///   - limit: The most bytes it may decompress to.
    /// - Returns: The decompressed data, or nil when it is corrupt, cut short or over the limit.
    static func decompress(_ data: Data, limit: Int) -> Data? {
        guard !data.isEmpty, let stream = ZSTD_createDStream() else { return nil }
        defer { ZSTD_freeDStream(stream) }
        guard ZSTD_isError(ZSTD_DCtx_setParameter(stream, ZSTD_d_windowLogMax, maxWindowLog)) == 0 else { return nil }
        // One byte of room past the limit tells data that fits exactly from data that is over it.
        var result = Data(count: limit + 1)
        let size: Int? = data.withUnsafeBytes { source in
            result.withUnsafeMutableBytes { destination in
                var input = ZSTD_inBuffer(src: source.baseAddress, size: source.count, pos: 0)
                var output = ZSTD_outBuffer(dst: destination.baseAddress, size: destination.count, pos: 0)
                while true {
                    let before = (input.pos, output.pos)
                    let remaining = ZSTD_decompressStream(stream, &output, &input)
                    guard ZSTD_isError(remaining) == 0, output.pos <= limit else { return nil }
                    if remaining == 0, input.pos == input.size { return output.pos }
                    // Without progress, the data was cut short.
                    guard (input.pos, output.pos) != before else { return nil }
                }
            }
        }
        return size.map { result.prefix($0) }
    }
}
