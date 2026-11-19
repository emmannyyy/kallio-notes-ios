import Foundation

/// `g_ascii_formatd(..., "%.8g", n)` — Xournal++'s coordinate and width format.
/// Port of `format/numberFormat.ts`, not `String(format: "%.8g")`: the C/JS form
/// strips trailing zeros and writes a two-digit exponent (`1e-05`).

public func formatXoppNumber(_ n: Double) -> String {
    if !n.isFinite || n == 0 { return "0" }
    let absN = abs(n)
    let exp = Int(floor(log10(absN)))
    if exp < -4 || exp >= 8 { return scientific(n) }
    let digits = max(0, 8 - exp - 1)
    var s = jsToFixed(n, digits)
    if s.contains(".") {
        while s.last == "0" { s.removeLast() }
        if s.last == "." { s.removeLast() }
    }
    if s == "-0" || s.isEmpty { return "0" }
    return s
}

/// JavaScript `Number#toFixed`: half away from zero, digit-for-digit.
private func jsToFixed(_ value: Double, _ digits: Int) -> String {
    let sign = value < 0 ? "-" : ""
    let body = String(format: "%.\(digits)f", locale: posixLocale, abs(value))
    return sign + body
}

/// JavaScript `toExponential(7)`, then drop trailing mantissa zeros and pad the exponent to two digits.
private func scientific(_ n: Double) -> String {
    // Apple's `%e` writes `E`. JavaScript's `toExponential` writes `e`.
    let raw = String(format: "%.7e", locale: posixLocale, n).replacingOccurrences(of: "E", with: "e")
    guard let eIndex = raw.firstIndex(of: "e") else { return raw }
    var mantissa = String(raw[..<eIndex])
    var exponent = String(raw[eIndex...])
    if mantissa.contains(".") {
        while mantissa.last == "0" { mantissa.removeLast() }
        if mantissa.last == "." { mantissa.removeLast() }
    }
    if exponent.count == 3 {
        let sign = exponent[exponent.index(exponent.startIndex, offsetBy: 1)]
        let digit = exponent[exponent.index(before: exponent.endIndex)]
        exponent = "e\(sign)0\(digit)"
    }
    if mantissa == "-0" || mantissa.isEmpty { return "0" }
    return mantissa + exponent
}

private let posixLocale = Locale(identifier: "en_US_POSIX")
