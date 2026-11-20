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

    /// The face Core Text should open for a Pango family name.
    static func faceName(_ family: String) -> String {
        let key = family.lowercased()
        if key == "sans" || key == "sans-serif" || key == "helvetica" || key == "helvetica neue" {
            return "Helvetica"
        }
        if key == "serif" { return "Times New Roman" }
        if key.hasPrefix("bradley hand") { return "Bradley Hand" }
        if key == "arial" { return "Arial" }
        if key == "liberation sans" || key == "nimbus sans" { return "Helvetica" }
        if key.hasPrefix("times") { return "Times New Roman" }
        if key == "system-ui" { return "Helvetica" }
        return family
    }

    static func font(spec: String, size: Double) -> CTFont {
        let parsed = parse(spec)
        let base = CTFontCreateWithName(faceName(parsed.family) as CFString, size, nil)
        var traits = CTFontSymbolicTraits()
        if parsed.weight >= 700 { traits.insert(.boldTrait) }
        if parsed.style == "italic" { traits.insert(.italicTrait) }
        if traits.isEmpty { return base }
        if let copied = CTFontCreateCopyWithSymbolicTraits(base, size, nil, traits, traits) {
            return copied
        }
        return base
    }
}
