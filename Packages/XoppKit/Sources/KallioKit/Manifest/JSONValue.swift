import CoreFoundation
import Foundation

/// A JSON value that keeps everything it reads, so unknown keys survive a
/// read/write cycle (spec §7).
public indirect enum KJSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([KJSON])
    case object([String: KJSON])

    /// Parses any JSON value. Numbers become `Double`; booleans are told apart
    /// from the number 0/1 through their Core Foundation type.
    public static func parse(_ data: Data) throws -> KJSON {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw KallioFormatError.invalidManifest("not JSON")
        }
        return try convert(object)
    }

    private static func convert(_ object: Any) throws -> KJSON {
        if object is NSNull {
            return .null
        }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.doubleValue)
        }
        if let string = object as? String {
            return .string(string)
        }
        if let array = object as? [Any] {
            var out: [KJSON] = []
            out.reserveCapacity(array.count)
            for item in array {
                out.append(try convert(item))
            }
            return .array(out)
        }
        if let dictionary = object as? [String: Any] {
            var out: [String: KJSON] = [:]
            out.reserveCapacity(dictionary.count)
            for (key, value) in dictionary {
                out[key] = try convert(value)
            }
            return .object(out)
        }
        throw KallioFormatError.invalidManifest("not JSON")
    }

    /// Compact JSON: no whitespace, object keys sorted by Unicode scalar values.
    public func serialized() -> Data {
        var out: [UInt8] = []
        write(into: &out)
        return Data(out)
    }

    private func write(into out: inout [UInt8]) {
        switch self {
        case .null:
            out.append(contentsOf: Array("null".utf8))
        case .bool(let value):
            out.append(contentsOf: Array((value ? "true" : "false").utf8))
        case .number(let value):
            writeNumber(value, into: &out)
        case .string(let value):
            writeString(value, into: &out)
        case .array(let items):
            out.append(0x5B) // [
            for (index, item) in items.enumerated() {
                if index > 0 { out.append(0x2C) } // ,
                item.write(into: &out)
            }
            out.append(0x5D) // ]
        case .object(let members):
            out.append(0x7B) // {
            let keys = members.keys.sorted {
                $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars)
            }
            for (index, key) in keys.enumerated() {
                if index > 0 { out.append(0x2C) }
                writeString(key, into: &out)
                out.append(0x3A) // :
                if let value = members[key] {
                    value.write(into: &out)
                }
            }
            out.append(0x7D) // }
        }
    }

    private func writeNumber(_ value: Double, into out: inout [UInt8]) {
        if !value.isFinite {
            out.append(0x30) // 0
            return
        }
        if value == value.rounded(), abs(value) < 9_007_199_254_740_992 {
            out.append(contentsOf: Array(String(Int64(value)).utf8))
        } else {
            out.append(contentsOf: Array("\(value)".utf8))
        }
    }

    private func writeString(_ string: String, into out: inout [UInt8]) {
        out.append(0x22) // "
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"":
                out.append(0x5C)
                out.append(0x22)
            case "\\":
                out.append(0x5C)
                out.append(0x5C)
            case "\n":
                out.append(0x5C)
                out.append(0x6E)
            case "\r":
                out.append(0x5C)
                out.append(0x72)
            case "\t":
                out.append(0x5C)
                out.append(0x74)
            default:
                if scalar.value < 0x20 {
                    out.append(contentsOf: Array(String(format: "\\u%04x", scalar.value).utf8))
                } else {
                    out.append(contentsOf: Array(String(scalar).utf8))
                }
            }
        }
        out.append(0x22)
    }
}
