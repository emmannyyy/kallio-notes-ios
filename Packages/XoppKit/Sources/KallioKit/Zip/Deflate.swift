import Foundation
import zlib

/// Failures of the raw Deflate layer. Callers turn these into `KallioZipError.corruptEntry`.
enum KallioDeflateError: Error, Equatable {
    case deflate(String)
    case inflate(String)
    case outputTooLarge
}

/// Raw Deflate (RFC 1951, zlib `windowBits = -15`), the only compression a `.kallio` entry uses.
enum KallioDeflate {
    /// Compresses `data` at `level` (0–9) with raw deflate.
    static func compress(_ data: Data, level: Int32) throws -> Data {
        var stream = z_stream()
        let started = deflateInit2_(
            &stream,
            level,
            Z_DEFLATED,
            -15,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard started == Z_OK else {
            throw KallioDeflateError.deflate("could not start deflate (\(started))")
        }
        defer { deflateEnd(&stream) }

        var out = Data()
        out.reserveCapacity(max(64, data.count / 2))
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)

        try data.withUnsafeBytes { raw in
            let input = raw.bindMemory(to: Bytef.self).baseAddress
            var fed = 0
            while true {
                if stream.avail_in == 0 && fed < raw.count {
                    // Feed in 16 MiB slices: `avail_in` is 32 bits wide.
                    let slice = min(raw.count - fed, 16 * 1024 * 1024)
                    stream.next_in = UnsafeMutablePointer(mutating: input! + fed)
                    stream.avail_in = uInt(slice)
                    fed += slice
                }
                let capacity = buffer.count
                var status: Int32 = Z_OK
                let produced = buffer.withUnsafeMutableBytes { output -> Int in
                    stream.next_out = output.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(capacity)
                    status = deflate(&stream, Z_FINISH)
                    return capacity - Int(stream.avail_out)
                }
                if produced > 0 {
                    out.append(contentsOf: buffer[0..<produced])
                }
                if status == Z_STREAM_END { return }
                guard status == Z_OK else {
                    throw KallioDeflateError.deflate("deflate failed (\(status))")
                }
                guard produced > 0 || stream.avail_in > 0 || fed < raw.count else {
                    throw KallioDeflateError.deflate("deflate made no progress")
                }
            }
        }
        return out
    }

    /// Inflates raw deflate bytes, refusing to produce more than `limit` bytes.
    static func decompress(_ data: Data, limit: Int) throws -> Data {
        var stream = z_stream()
        let started = inflateInit2_(
            &stream,
            -15,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard started == Z_OK else {
            throw KallioDeflateError.inflate("could not start inflate (\(started))")
        }
        defer { inflateEnd(&stream) }

        var out = Data()
        out.reserveCapacity(min(limit, max(64, data.count * 4)))
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)

        try data.withUnsafeBytes { raw in
            let input = raw.bindMemory(to: Bytef.self).baseAddress
            var fed = 0
            while true {
                if stream.avail_in == 0 && fed < raw.count {
                    let slice = min(raw.count - fed, 16 * 1024 * 1024)
                    stream.next_in = UnsafeMutablePointer(mutating: input! + fed)
                    stream.avail_in = uInt(slice)
                    fed += slice
                }
                let capacity = buffer.count
                var status: Int32 = Z_OK
                let produced = buffer.withUnsafeMutableBytes { output -> Int in
                    stream.next_out = output.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(capacity)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return capacity - Int(stream.avail_out)
                }
                if produced > 0 {
                    guard produced <= limit - out.count else {
                        throw KallioDeflateError.outputTooLarge
                    }
                    out.append(contentsOf: buffer[0..<produced])
                }
                if status == Z_STREAM_END { return }
                guard status == Z_OK else {
                    throw KallioDeflateError.inflate("inflate failed (\(status))")
                }
                guard produced > 0 || stream.avail_in > 0 || fed < raw.count else {
                    throw KallioDeflateError.inflate("truncated deflate data")
                }
            }
        }
        return out
    }
}

/// CRC-32 (the zlib/PNG polynomial) of `data`.
func kallioCRC32(_ data: Data) -> UInt32 {
    var crc = uLong(0)
    data.withUnsafeBytes { raw in
        guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { return }
        var offset = 0
        while offset < raw.count {
            let slice = min(raw.count - offset, 1 << 20)
            crc = zlib.crc32(crc, base + offset, uInt(slice))
            offset += slice
        }
    }
    return UInt32(truncatingIfNeeded: crc)
}
