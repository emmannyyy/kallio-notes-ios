import Foundation

/// Protocol Buffers wire types (spec §4.1).
enum KallioWireType: UInt8 {
    case varint = 0
    case fixed64 = 1
    case lengthDelimited = 2
    case startGroup = 3
    case endGroup = 4
    case fixed32 = 5
}

/// Zig-zag encoding of a signed 32-bit integer (spec §4.1).
@inline(__always)
func kallioZigzag(_ value: Int32) -> UInt64 {
    UInt64(UInt32(bitPattern: (value << 1) ^ (value >> 31)))
}

/// Inverse of `kallioZigzag`.
@inline(__always)
func kallioUnzigzag(_ value: UInt64) -> Int32 {
    let u = UInt32(truncatingIfNeeded: value)
    return Int32(bitPattern: (u >> 1) ^ ((0 as UInt32) &- (u & 1)))
}

/// A forward-only reader over a Protocol Buffers message. Sub-messages share the
/// same buffer and only move `pos`/`end`, so decoding never copies.
struct KallioWireReader {
    let bytes: UnsafeRawBufferPointer
    var pos: Int
    let end: Int

    init(_ bytes: UnsafeRawBufferPointer) {
        self.bytes = bytes
        self.pos = 0
        self.end = bytes.count
    }

    init(bytes: UnsafeRawBufferPointer, pos: Int, end: Int) {
        self.bytes = bytes
        self.pos = pos
        self.end = end
    }

    var isAtEnd: Bool { pos >= end }

    @inline(__always)
    mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var i = pos
        var k = 0
        while k < 10 {
            guard i < end else {
                throw KallioFormatError.corruptPage("truncated varint")
            }
            let b = bytes[i]
            i += 1
            result |= UInt64(b & 0x7F) << shift
            if b & 0x80 == 0 {
                pos = i
                return result
            }
            shift += 7
            k += 1
        }
        throw KallioFormatError.corruptPage("varint longer than 10 bytes")
    }

    @inline(__always)
    mutating func readKey() throws -> (field: Int, wire: UInt8) {
        let key = try readVarint()
        let field = Int(key >> 3)
        let wire = UInt8(key & 0x7)
        guard field != 0 else {
            throw KallioFormatError.corruptPage("field number 0")
        }
        return (field, wire)
    }

    mutating func readLengthDelimitedRange() throws -> Range<Int> {
        let length = try readVarint()
        let remaining = end - pos
        guard length <= UInt64(remaining) else {
            throw KallioFormatError.corruptPage("length past the end")
        }
        let start = pos
        pos += Int(length)
        return start..<pos
    }

    @inline(__always)
    mutating func readFixed32() throws -> UInt32 {
        guard end - pos >= 4 else {
            throw KallioFormatError.corruptPage("truncated fixed32")
        }
        let value = UInt32(bytes[pos])
            | (UInt32(bytes[pos + 1]) << 8)
            | (UInt32(bytes[pos + 2]) << 16)
            | (UInt32(bytes[pos + 3]) << 24)
        pos += 4
        return value
    }

    @inline(__always)
    mutating func readFixed64() throws -> UInt64 {
        guard end - pos >= 8 else {
            throw KallioFormatError.corruptPage("truncated fixed64")
        }
        var value: UInt64 = 0
        for k in 0..<8 {
            value |= UInt64(bytes[pos + k]) << (8 * UInt64(k))
        }
        pos += 8
        return value
    }

    @inline(__always)
    mutating func readDouble() throws -> Double {
        Double(bitPattern: try readFixed64())
    }

    mutating func readString() throws -> String {
        let range = try readLengthDelimitedRange()
        let slice = UnsafeRawBufferPointer(rebasing: bytes[range])
        guard let string = String(bytes: slice, encoding: .utf8) else {
            throw KallioFormatError.corruptPage("invalid UTF-8")
        }
        return string
    }

    mutating func readBytes() throws -> Data {
        let range = try readLengthDelimitedRange()
        return Data(bytes[range])
    }

    /// Skips a field of a wire type this codec does not know. Group wire types
    /// (3, 4) and the unassigned 6, 7 are corrupt.
    mutating func skipField(wire: UInt8) throws {
        switch wire {
        case 0:
            _ = try readVarint()
        case 1:
            try skipBytes(8)
        case 2:
            _ = try readLengthDelimitedRange()
        case 5:
            try skipBytes(4)
        default:
            throw KallioFormatError.corruptPage("wire type \(wire) not allowed")
        }
    }

    private mutating func skipBytes(_ count: Int) throws {
        guard end - pos >= count else {
            throw KallioFormatError.corruptPage("truncated fixed field")
        }
        pos += count
    }

    /// The raw bytes read since `start`, key and value together.
    func rawBytes(from start: Int) -> [UInt8] {
        Array(bytes[start..<pos])
    }
}

/// Appends Protocol Buffers fields to a byte array. Callers only ever append
/// canonical fields (increasing field number, defaults omitted).
struct KallioWireWriter {
    var out: [UInt8] = []

    init() {}

    mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            out.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        out.append(UInt8(v))
    }

    mutating func key(_ field: Int, _ wire: UInt8) {
        varint(UInt64(field) << 3 | UInt64(wire))
    }

    mutating func uint32Field(_ field: Int, _ value: UInt32) {
        key(field, KallioWireType.varint.rawValue)
        varint(UInt64(value))
    }

    mutating func boolField(_ field: Int, _ value: Bool) {
        key(field, KallioWireType.varint.rawValue)
        varint(value ? 1 : 0)
    }

    mutating func fixed32Field(_ field: Int, _ value: UInt32) {
        key(field, KallioWireType.fixed32.rawValue)
        out.append(UInt8(value & 0xFF))
        out.append(UInt8((value >> 8) & 0xFF))
        out.append(UInt8((value >> 16) & 0xFF))
        out.append(UInt8((value >> 24) & 0xFF))
    }

    mutating func fixed64Field(_ field: Int, _ value: UInt64) {
        key(field, KallioWireType.fixed64.rawValue)
        for k in 0..<8 {
            out.append(UInt8((value >> (8 * UInt64(k))) & 0xFF))
        }
    }

    mutating func doubleField(_ field: Int, _ value: Double) {
        fixed64Field(field, value.bitPattern)
    }

    mutating func stringField(_ field: Int, _ value: String) {
        let utf8 = Array(value.utf8)
        key(field, KallioWireType.lengthDelimited.rawValue)
        varint(UInt64(utf8.count))
        out.append(contentsOf: utf8)
    }

    mutating func bytesField(_ field: Int, _ value: Data) {
        key(field, KallioWireType.lengthDelimited.rawValue)
        varint(UInt64(value.count))
        out.append(contentsOf: value)
    }

    mutating func messageField(_ field: Int, _ body: [UInt8]) {
        key(field, KallioWireType.lengthDelimited.rawValue)
        varint(UInt64(body.count))
        out.append(contentsOf: body)
    }

    /// A packed repeated field. An empty payload writes nothing at all.
    mutating func packedField(_ field: Int, _ body: [UInt8]) {
        guard !body.isEmpty else { return }
        messageField(field, body)
    }
}
