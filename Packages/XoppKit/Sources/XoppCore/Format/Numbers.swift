import Darwin
import Foundation

/// `strtod_l` with a nil locale, so a process locale cannot change the decimal point.
@_silgen_name("strtod_l")
private func strtod_l(
    _ nptr: UnsafePointer<CChar>?,
    _ endptr: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
    _ loc: locale_t?
) -> Double

/// Scan numbers the way Xournal++'s `from_chars` loop does: a leading number, leftover junk ignored.
/// Port of `format/numbers.ts`.
public func scanDoubles(_ s: String) -> [Double] {
    var copy = s
    var result: [Double] = []
    copy.withUTF8 { bytes in
        result = scanDoubles(in: bytes, start: 0, end: bytes.count)
    }
    return result
}

func scanDoubles(in bytes: UnsafeBufferPointer<UInt8>, start: Int, end: Int) -> [Double] {
    var out: [Double] = []
    var i = start
    while i < end {
        let c = bytes[i]
        if isScanSpace(c) {
            i += 1
            continue
        }
        let tokenStart = i
        if c == UInt8(ascii: "+") || c == UInt8(ascii: "-") { i += 1 }
        let digits = i
        while i < end, isDigit(bytes[i]) { i += 1 }
        var sawDigit = i > digits
        if i < end, bytes[i] == UInt8(ascii: ".") {
            i += 1
            let frac = i
            while i < end, isDigit(bytes[i]) { i += 1 }
            if i > frac { sawDigit = true }
        }
        if !sawDigit {
            i = tokenStart + 1
            continue
        }
        if i < end, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
            let ePos = i
            i += 1
            if i < end, bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") { i += 1 }
            let exp = i
            while i < end, isDigit(bytes[i]) { i += 1 }
            if i == exp { i = ePos }
        }
        out.append(asciiDouble(bytes, tokenStart, i))
    }
    return out
}

/// Integer attribute with trailing junk (`1ll` → 1). Port of `parseIntLoose`.
public func parseIntLoose(_ s: String, fallback: Int) -> Int {
    var i = s.startIndex
    while i < s.endIndex, isJSWhitespace(s[i]) {
        i = s.index(after: i)
    }
    guard i < s.endIndex else { return fallback }
    var j = i
    if s[j] == "+" || s[j] == "-" {
        j = s.index(after: j)
    }
    let digits = j
    while j < s.endIndex, isASCIIDigit(s[j]) {
        j = s.index(after: j)
    }
    if j == digits { return fallback }
    let token = String(s[i..<j])
    if let n = Int(token) { return n }
    guard let wide = Double(token), wide.isFinite, wide >= Double(Int.min), wide <= Double(Int.max) else {
        return fallback
    }
    return Int(wide)
}

/// First number in `s`, or `fallback` when there is none. Port of `parseDoubleLoose`.
public func parseDoubleLoose(_ s: String, fallback: Double) -> Double {
    let nums = scanDoubles(s)
    return nums.first ?? fallback
}

private func isScanSpace(_ c: UInt8) -> Bool {
    c == 32 || c == 9 || c == 10 || c == 13 || c == 12
}

private func isDigit(_ c: UInt8) -> Bool {
    c >= 48 && c <= 57
}

private func isASCIIDigit(_ c: Character) -> Bool {
    guard let v = c.asciiValue else { return false }
    return v >= 48 && v <= 57
}

/// JavaScript `\s`: the ASCII set plus the Unicode spaces `String.trim` / regex treat as space.
private func isJSWhitespace(_ c: Character) -> Bool {
    c.unicodeScalars.allSatisfy { scalar in
        if scalar.value <= 32 && (scalar.value == 32 || scalar.value == 9 || scalar.value == 10
            || scalar.value == 11 || scalar.value == 12 || scalar.value == 13) {
            return true
        }
        switch scalar.value {
        case 0x00A0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        case 0x2000...0x200A:
            return true
        default:
            return false
        }
    }
}

private func asciiDouble(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> Double {
    let n = end - start
    if n <= 0 { return .nan }
    return withUnsafeTemporaryAllocation(of: CChar.self, capacity: n + 1) { buf in
        guard let base = buf.baseAddress else { return .nan }
        for i in 0..<n {
            base[i] = CChar(bitPattern: bytes[start + i])
        }
        base[n] = 0
        return strtod_l(base, nil, nil)
    }
}
