import Foundation
import zlib

public struct XoppFormatError: Error, Equatable, CustomStringConvertible {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { message }
}

/// Gunzip when the bytes start with `1f 8b`. Anything else is returned as plain XML.
/// Port of `format/io.ts` `decodeXopp`.
public func decodeXopp(_ data: Data) throws -> Data {
    let gzip = data.withUnsafeBytes { raw -> Bool in
        guard raw.count >= 2 else { return false }
        let bytes = raw.bindMemory(to: UInt8.self)
        return bytes[0] == 0x1f && bytes[1] == 0x8b
    }
    if !gzip { return data }
    return try gunzip(data)
}

private func gunzip(_ data: Data) throws -> Data {
    try data.withUnsafeBytes { raw in
        guard let base = raw.bindMemory(to: UInt8.self).baseAddress, raw.count >= 2 else {
            throw XoppFormatError("Bad gzip: empty input")
        }
        var stream = z_stream()
        let window = MAX_WBITS + 16
        let opened = inflateInit2_(&stream, window, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard opened == Z_OK else {
            throw XoppFormatError("Bad gzip: could not start inflate")
        }
        defer { inflateEnd(&stream) }
        stream.next_in = UnsafeMutablePointer(mutating: base)
        stream.avail_in = uInt(data.count)

        var out = Data()
        out.reserveCapacity(gzipReserve(data))
        let chunk = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunk)
        while true {
            var produced = 0
            let status: Int32 = buffer.withUnsafeMutableBytes { outRaw in
                stream.next_out = outRaw.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = uInt(chunk)
                let code = inflate(&stream, Z_NO_FLUSH)
                produced = chunk - Int(stream.avail_out)
                return code
            }
            if produced > 0 {
                out.append(contentsOf: buffer.prefix(produced))
            }
            if status == Z_STREAM_END {
                if stream.avail_in != 0 {
                    throw XoppFormatError("Bad gzip: trailing garbage")
                }
                return out
            }
            if status != Z_OK {
                throw XoppFormatError("Bad gzip: \(gzipStatus(status))")
            }
            if produced == 0 && stream.avail_in == 0 {
                throw XoppFormatError("Bad gzip: truncated input")
            }
        }
    }
}

/// Gzip with zlib defaults. The compressed bytes are not meant to match any other writer;
/// `gunzip` of the result is the XML that was passed in.
public func encodeXopp(_ xml: Data) throws -> Data {
    try xml.withUnsafeBytes { raw in
        var stream = z_stream()
        let opened = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            MAX_WBITS + 16,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard opened == Z_OK else {
            throw XoppFormatError("Could not start deflate")
        }
        defer { deflateEnd(&stream) }
        if let base = raw.bindMemory(to: UInt8.self).baseAddress, raw.count > 0 {
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(raw.count)
        }
        var out = Data()
        out.reserveCapacity(max(64, xml.count / 4))
        let chunk = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunk)
        var status = Z_OK
        while status == Z_OK {
            let step: (code: Int32, produced: Int) = buffer.withUnsafeMutableBytes { outRaw in
                stream.next_out = outRaw.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = uInt(chunk)
                let code = deflate(&stream, Z_FINISH)
                return (code, chunk - Int(stream.avail_out))
            }
            status = step.code
            if step.produced > 0 {
                out.append(contentsOf: buffer.prefix(step.produced))
            }
            if status == Z_OK && step.produced == 0 {
                throw XoppFormatError("Could not finish deflate")
            }
        }
        guard status == Z_STREAM_END else {
            throw XoppFormatError("Could not finish deflate: \(gzipStatus(status))")
        }
        return out
    }
}

/// Uncompressed size from the gzip ISIZE trailer (last 4 bytes, little-endian).
/// Capped so a hostile trailer cannot reserve gigabytes up front.
private func gzipReserve(_ data: Data) -> Int {
    let cap = 64 * 1024 * 1024
    // A hostile ISIZE must not reserve more than about the worst deflate expansion.
    let expansion = data.count > 0 && data.count <= cap / 1032 ? data.count * 1032 : cap
    let modest = min(cap, expansion, max(64, data.count * 2))
    guard data.count >= 4 else { return modest }
    let isize = data.withUnsafeBytes { raw -> Int in
        let bytes = raw.bindMemory(to: UInt8.self)
        let index = bytes.count - 4
        let value = UInt32(bytes[index])
            | (UInt32(bytes[index + 1]) << 8)
            | (UInt32(bytes[index + 2]) << 16)
            | (UInt32(bytes[index + 3]) << 24)
        return Int(value)
    }
    if isize <= 0 { return modest }
    return min(cap, expansion, isize)
}

private func gzipStatus(_ code: Int32) -> String {
    switch code {
    case Z_DATA_ERROR: return "data error"
    case Z_MEM_ERROR: return "out of memory"
    case Z_BUF_ERROR: return "truncated input"
    case Z_STREAM_ERROR: return "stream error"
    default: return "error \(code)"
    }
}
