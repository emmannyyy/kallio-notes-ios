import CoreText
import Foundation

struct ParsedFont: Equatable {
    var family: String
    var weight: Int
    var style: String
}

/// Pango font description → a Core Text font.
/// Sans maps to Helvetica, Serif to Times New Roman, Bradley Hand stays handwriting.
enum FontMap {
    static func parse(_ spec: String) -> ParsedFont {
        var family = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        var weight = 400
        var style = "normal"
        let comma = family.split(separator: ",", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        family = comma.first ?? ""
        for extra in comma.dropFirst() {
            if extra.range(of: "bold", options: .caseInsensitive) != nil { weight = 700 }
            if extra.range(of: "italic", options: .caseInsensitive) != nil
                || extra.range(of: "oblique", options: .caseInsensitive) != nil {
                style = "italic"
            }
        }
        var words = family.split { $0.isWhitespace }.map(String.init)
        while words.count > 1 {
            let last = words[words.count - 1]
            if last.compare("bold", options: .caseInsensitive) == .orderedSame {
                weight = 700
                words.removeLast()
                continue
            }
            if last.compare("italic", options: .caseInsensitive) == .orderedSame
                || last.compare("oblique", options: .caseInsensitive) == .orderedSame {
                style = "italic"
                words.removeLast()
                continue
            }
            if last.compare("regular", options: .caseInsensitive) == .orderedSame {
                words.removeLast()
                continue
            }
            break
        }
        let joined = words.joined(separator: " ")
        return ParsedFont(family: joined.isEmpty ? "sans-serif" : joined, weight: weight, style: style)
    }

    /// PostScript names. `CTFontCreateWithName` on a display name takes the slow path.
    static func faceName(_ family: String) -> String {
        let key = family.lowercased()
        if key == "sans" || key == "sans-serif" || key == "helvetica" || key == "helvetica neue" {
            return "Helvetica"
        }
        if key == "serif" { return "TimesNewRomanPSMT" }
        if key.hasPrefix("bradley hand") { return "BradleyHandITCTT-Bold" }
        if key == "arial" { return "ArialMT" }
        if key == "liberation sans" || key == "nimbus sans" { return "Helvetica" }
        if key.hasPrefix("times") { return "TimesNewRomanPSMT" }
        if key == "system-ui" { return "Helvetica" }
        return family
    }

    static func font(spec: String, size: Double) -> CTFont {
        FontStore.shared.font(spec: spec, size: size)
    }

    fileprivate static func makeFont(parsed: ParsedFont, size: Double) -> CTFont {
        let base = CTFontCreateWithName(faceName(parsed.family) as CFString, CGFloat(size), nil)
        var traits = CTFontSymbolicTraits()
        if parsed.weight >= 700 { traits.insert(.boldTrait) }
        if parsed.style == "italic" { traits.insert(.italicTrait) }
        if traits.isEmpty { return base }
        if let copied = CTFontCreateCopyWithSymbolicTraits(base, CGFloat(size), nil, traits, traits) {
            return copied
        }
        return base
    }
}

/// One font per family, size and style. The raster queue and the exporter share it.
private final class FontStore: @unchecked Sendable {
    static let shared = FontStore()

    private struct Key: Hashable {
        var family: String
        var sizeBits: UInt64
        var weight: Int
        var style: String
    }

    private let lock = NSLock()
    private var fonts: [Key: CTFont] = [:]

    func font(spec: String, size: Double) -> CTFont {
        let parsed = FontMap.parse(spec)
        let key = Key(
            family: parsed.family,
            sizeBits: size.bitPattern,
            weight: parsed.weight,
            style: parsed.style
        )
        lock.lock()
        if let hit = fonts[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let created = FontMap.makeFont(parsed: parsed, size: size)
        lock.lock()
        if let hit = fonts[key] {
            lock.unlock()
            return hit
        }
        fonts[key] = created
        lock.unlock()
        return created
    }
}
