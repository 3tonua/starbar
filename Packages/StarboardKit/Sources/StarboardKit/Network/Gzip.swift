import Foundation
import zlib

enum Gzip {
    static func decompress(_ data: Data) throws -> Data {
        if data.starts(with: [0x1f, 0x8b]) {
            return try gunzip(data)
        }
        return data
    }

    static func compress(_ data: Data) throws -> Data {
        try process(data, initialize: { stream in
            deflateInit2_(
                stream,
                Z_DEFAULT_COMPRESSION,
                Z_DEFLATED,
                15 + 16,
                8,
                Z_DEFAULT_STRATEGY,
                ZLIB_VERSION,
                Int32(MemoryLayout<z_stream>.size)
            )
        }, step: { stream, flush in
            zlib.deflate(stream, flush)
        }, finish: { stream in
            deflateEnd(stream)
        }, finishingFlush: Z_FINISH)
    }

    private static func gunzip(_ data: Data) throws -> Data {
        try process(data, initialize: { stream in
            inflateInit2_(stream, 15 + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        }, step: { stream, flush in
            zlib.inflate(stream, flush)
        }, finish: { stream in
            inflateEnd(stream)
        }, finishingFlush: Z_NO_FLUSH)
    }

    private static func process(
        _ data: Data,
        initialize: (UnsafeMutablePointer<z_stream>) -> Int32,
        step: (UnsafeMutablePointer<z_stream>, Int32) -> Int32,
        finish: (UnsafeMutablePointer<z_stream>) -> Int32,
        finishingFlush: Int32
    ) throws -> Data {
        var stream = z_stream()
        var status = initialize(&stream)
        guard status == Z_OK else { throw StarboardError.decodingFailed }
        defer { _ = finish(&stream) }

        let chunk = 16_384
        var output = Data()
        data.withUnsafeBytes { raw in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: raw.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(data.count)
            repeat {
                var buffer = [UInt8](repeating: 0, count: chunk)
                let written: Int = buffer.withUnsafeMutableBytes { out in
                    stream.next_out = out.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunk)
                    status = step(&stream, finishingFlush)
                    return chunk - Int(stream.avail_out)
                }
                output.append(buffer, count: written)
            } while status == Z_OK
        }
        guard status == Z_STREAM_END else { throw StarboardError.decodingFailed }
        return output
    }
}
