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
        out.reserveCapacity(data.count * 2)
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
            if status == Z_STREAM_END { return out }
            if status != Z_OK {
                throw XoppFormatError("Bad gzip: \(gzipStatus(status))")
            }
            if produced == 0 && stream.avail_in == 0 {
                throw XoppFormatError("Bad gzip: truncated input")
            }
        }
    }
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
