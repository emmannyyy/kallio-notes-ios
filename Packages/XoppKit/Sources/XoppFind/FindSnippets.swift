import Foundation

/// Snippets for the results list: white space collapsed, about `length` characters around the match.
public enum FindSnippets {
    public static let length = 60

    /// Runs of white space (including line breaks) as one space, trimmed.
    public static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A snippet of `text` (already cleaned) around `match`. Cut ends get an ellipsis.
    public static func cut(_ text: String, around match: Range<String.Index>, length: Int = length) -> FindSnippet {
        let total = text.count
        let matchStart = text.distance(from: text.startIndex, to: match.lowerBound)
        let matchLength = text.distance(from: match.lowerBound, to: match.upperBound)
        var start = 0
        var end = total
        if total > length {
            // Centre the match, then slide the window back inside the text.
            start = max(0, matchStart - max(0, length - matchLength) / 2)
            end = min(total, start + max(length, matchLength))
            start = max(0, min(start, end - length))
        }
        var lower = text.index(text.startIndex, offsetBy: start)
        var upper = text.index(text.startIndex, offsetBy: end)
        // Don't cut a word in half when a space is near (never moving into the match).
        if start > 0, let space = text[lower..<match.lowerBound].firstIndex(of: " "),
           text.distance(from: lower, to: space) <= 12 {
            lower = text.index(after: space)
        }
        if end < total, upper > match.upperBound, let space = text[match.upperBound..<upper].lastIndex(of: " "),
           text.distance(from: space, to: upper) <= 12 {
            upper = space
        }
        let prefix = lower > text.startIndex ? "…" : ""
        let suffix = upper < text.endIndex ? "…" : ""
        let body = prefix + String(text[lower..<upper]) + suffix
        let location = prefix.utf16.count + text[lower..<match.lowerBound].utf16.count
        let matchUnits = text[match].utf16.count
        return FindSnippet(text: body, highlight: NSRange(location: location, length: matchUnits))
    }

    /// A snippet of raw `text` around the first place `query` appears. `expected` picks the
    /// occurrence nearest to that character offset instead (used for PDF selections).
    public static func make(
        _ text: String,
        query: String,
        near expected: Int? = nil,
        options: String.CompareOptions = [.caseInsensitive],
        length: Int = length
    ) -> FindSnippet {
        let cleaned = clean(text)
        var best: Range<String.Index>?
        var bestDistance = Int.max
        var from = cleaned.startIndex
        let needle = clean(query)
        while !needle.isEmpty, from < cleaned.endIndex,
              let found = cleaned.range(of: needle, options: options, range: from..<cleaned.endIndex) {
            let distance = abs(cleaned.distance(from: cleaned.startIndex, to: found.lowerBound) - (expected ?? 0))
            if distance < bestDistance {
                best = found
                bestDistance = distance
            }
            if expected == nil { break }
            from = cleaned.index(after: found.lowerBound)
        }
        guard let best else {
            // The match could not be located (odd case folding): show the start of the text.
            let head = String(cleaned.prefix(length))
            return FindSnippet(text: head.count < cleaned.count ? head + "…" : head, highlight: NSRange(location: 0, length: 0))
        }
        return cut(cleaned, around: best, length: length)
    }
}
