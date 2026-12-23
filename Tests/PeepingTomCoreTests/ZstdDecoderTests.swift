import Foundation
import Testing
import libzstd

@testable import PeepingTomCore

@Suite struct ZstdDecoderTests {
    private let data = Data(String(repeating: "Example text. ", count: 1_000).utf8)

    @Test func theLimitIsExact() {
        #expect(ZstdDecoder.decompress(compress(data), limit: data.count) == data)
        #expect(ZstdDecoder.decompress(compress(data), limit: data.count - 1) == nil)
    }

    @Test func badDataIsRefused() {
        #expect(ZstdDecoder.decompress(Data(), limit: 100) == nil)
        #expect(ZstdDecoder.decompress(Data("not zstd".utf8), limit: 100) == nil)
        #expect(ZstdDecoder.decompress(compress(data).dropLast(), limit: data.count) == nil)
        #expect(ZstdDecoder.decompress(compress(data) + Data([1]), limit: data.count) == nil)
    }
}

/// Compresses data with zstd, as a server does.
func compress(_ data: Data) -> Data {
    var result = Data(count: ZSTD_compressBound(data.count))
    let size = result.withUnsafeMutableBytes { destination in
        data.withUnsafeBytes { source in
            ZSTD_compress(destination.baseAddress, destination.count, source.baseAddress, source.count, 3)
        }
    }
    precondition(ZSTD_isError(size) == 0)
    return result.prefix(size)
}
