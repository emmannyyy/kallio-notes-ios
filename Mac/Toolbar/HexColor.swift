import Foundation
import XoppCore

/// The hex field of the colour picker. Written here rather than reusing XoppCore's
/// `hexToColor` / `parseHexInput`, so the accepted spelling is exactly what the field shows.
enum HexColor {
    /// `"2f62e6"`, `"#2F62E6"` and `" #2f62e6 "` all mean `Rgba(r: 47, g: 98, b: 230)`.
    /// A `#`-less or `#`-prefixed run of exactly six hex digits is the only accepted form.
    static func parse(_ text: String) -> Rgba? {
        var digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6 else { return nil }
        guard digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        guard let value = Int(digits, radix: 16) else { return nil }
        return Rgba(
            r: UInt8((value >> 16) & 0xFF),
            g: UInt8((value >> 8) & 0xFF),
            b: UInt8(value & 0xFF)
        )
    }

    /// `Rgba(r: 47, g: 98, b: 230)` → `"#2F62E6"`: upper case, alpha ignored.
    static func format(_ color: Rgba) -> String {
        String(format: "#%02X%02X%02X", Int(color.r), Int(color.g), Int(color.b))
    }
}
