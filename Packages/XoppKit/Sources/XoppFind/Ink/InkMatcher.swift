import Foundation

/// One handwriting hit.
public struct InkMatch: Equatable, Sendable {
    public var pageKey: String
    /// Boxes to highlight, in page points: the matched words, or the whole line when word boxes
    /// are not known. Padded by `InkMatcher.padding`.
    public var boxes: [InkBox]
    /// The recognised line, words separated by one space.
    public var snippet: String
    /// The matched words within `snippet`, as character offsets (for bold).
    public var snippetMatch: Range<Int>
    /// `false` for a one-letter-off match.
    public var exact: Bool
    /// The whole line's box, for ordering top to bottom, left to right.
    public var lineBox: InkBox
}

/// Matches a query against recognised lines (spec §5): substring over each line's top readings,
/// ignoring case and accents. With `typoTolerance` (handwriting, not scans), queries of 5+ letters
/// also accept words one edit away.
public enum InkMatcher {
    public static let padding = 2.0
    static let minimumLength = 2
    static let typoLetters = 5

    /// Exact hits first, then near hits; each group in the order of `pages`, then top to bottom.
    public static func matches(
        query: String,
        pages: [(key: String, entry: InkPageEntry)],
        typoTolerance: Bool = true
    ) -> [InkMatch] {
        guard let query = Query(query, typoTolerance: typoTolerance) else { return [] }
        let all = pages.flatMap { page in pageMatches(query, key: page.key, entry: page.entry) }
        return all.filter(\.exact) + all.filter { !$0.exact }
    }

    public static func matches(
        query: String,
        key: String,
        entry: InkPageEntry,
        typoTolerance: Bool = true
    ) -> [InkMatch] {
        matches(query: query, pages: [(key: key, entry: entry)], typoTolerance: typoTolerance)
    }

    private struct Query {
        let text: String
        let firstWord: String
        let wordCount: Int
        let allowsTypo: Bool

        init?(_ raw: String, typoTolerance: Bool) {
            let text = InkMatcher.fold(FindQuery.normalize(raw))
            guard text.count >= InkMatcher.minimumLength else { return nil }
            self.text = text
            let words = InkLine.words(of: text)
            firstWord = words.first.map(String.init) ?? text
            wordCount = words.count
            allowsTypo = typoTolerance && text.filter(\.isLetter).count >= InkMatcher.typoLetters
        }
    }

    static func fold(_ text: String) -> String {
        // Most words are ASCII, where lower-casing is the whole job and much cheaper.
        if text.utf8.allSatisfy({ $0 < 128 }) { return text.lowercased() }
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func pageMatches(_ query: Query, key: String, entry: InkPageEntry) -> [InkMatch] {
        let lines = entry.lines.sorted {
            $0.box.y != $1.box.y ? $0.box.y < $1.box.y : $0.box.x < $1.box.x
        }
        return lines.flatMap { line in lineMatches(query, key: key, line: line) }
    }

    /// One match per occurrence, all from the reading that matches best.
    private static func lineMatches(_ query: Query, key: String, line: InkLine) -> [InkMatch] {
        // Exact only: a reading without the first word cannot match, and splitting into words is
        // the slow part. This matters for scans, with thousands of printed lines.
        if !query.allowsTypo,
           !line.candidates.contains(where: { fold($0.text).range(of: query.firstWord, options: .literal) != nil }) {
            return []
        }
        let readings = line.candidates.map { InkLine.words(of: $0.text) }
        let folded = readings.map { words in words.map { fold(String($0)) } }
        var best: (reading: Int, spans: [ClosedRange<Int>]) = (0, [])
        for (index, words) in folded.enumerated() {
            let spans = exactSpans(query, words: words)
            if spans.count > best.spans.count { best = (index, spans) }
        }
        var exact = true
        if best.spans.isEmpty, query.allowsTypo {
            exact = false
            for (index, words) in folded.enumerated() {
                let spans = typoSpans(query, words: words.map(trimmed))
                if spans.count > best.spans.count { best = (index, spans) }
            }
        }
        guard !best.spans.isEmpty else { return [] }
        let words = readings[best.reading]
        return best.spans.map { span in
            let before = words[..<span.lowerBound].reduce(0) { $0 + $1.count + 1 }
            let length = words[span].reduce(0) { $0 + $1.count + 1 } - 1
            return InkMatch(
                pageKey: key,
                boxes: boxes(line, span: span, reading: best.reading, wordCount: words.count),
                snippet: words.joined(separator: " "),
                snippetMatch: before..<(before + length),
                exact: exact,
                lineBox: line.box
            )
        }
    }

    /// Word ranges touched by each non-overlapping occurrence of the query in the line.
    private static func exactSpans(_ query: Query, words: [String]) -> [ClosedRange<Int>] {
        guard !words.isEmpty else { return [] }
        let line = words.joined(separator: " ")
        var spans: [ClosedRange<Int>] = []
        var from = line.startIndex
        while let found = line.range(of: query.text, options: .literal, range: from..<line.endIndex) {
            let start = line.distance(from: line.startIndex, to: found.lowerBound)
            let end = start + line.distance(from: found.lowerBound, to: found.upperBound) - 1
            if let first = wordIndex(at: start, words: words), let last = wordIndex(at: end, words: words) {
                spans.append(first...max(first, last))
            }
            from = found.upperBound
        }
        return spans
    }

    private static func wordIndex(at offset: Int, words: [String]) -> Int? {
        var position = 0
        for (index, word) in words.enumerated() {
            position += word.count
            if offset <= position { return index }
            position += 1
        }
        return words.isEmpty ? nil : words.count - 1
    }

    /// Word runs within one edit of the query. A single edit can add or remove a space, so runs
    /// one word shorter or longer than the query are tried too.
    private static func typoSpans(_ query: Query, words: [String]) -> [ClosedRange<Int>] {
        let target = Array(query.text)
        var spans: [ClosedRange<Int>] = []
        var start = 0
        let sizes = [query.wordCount, query.wordCount - 1, query.wordCount + 1].filter { $0 >= 1 }
        while start < words.count {
            var matched = 0
            for size in sizes where start + size <= words.count {
                let run = words[start..<(start + size)].joined(separator: " ")
                if withinOneEdit(Array(run), target) {
                    matched = size
                    break
                }
            }
            if matched > 0 {
                spans.append(start...(start + matched - 1))
                start += matched
            } else {
                start += 1
            }
        }
        return spans
    }

    private static func trimmed(_ word: String) -> String {
        word.trimmingCharacters(in: .punctuationCharacters)
    }

    /// Levenshtein distance ≤ 1, in one pass.
    static func withinOneEdit(_ a: [Character], _ b: [Character]) -> Bool {
        if abs(a.count - b.count) > 1 { return false }
        let short = a.count <= b.count ? a : b
        let long = a.count <= b.count ? b : a
        var i = 0
        while i < short.count && short[i] == long[i] { i += 1 }
        if i == short.count { return true }
        // Skip the one differing character: substitution when equal lengths, else insertion.
        let skip = short.count == long.count ? 1 : 0
        return short[(i + skip)...].elementsEqual(long[(i + 1)...])
    }

    /// Word boxes exist for the best reading. Another reading borrows them when it has the same
    /// number of words; otherwise, or when a box is missing, the whole line is highlighted.
    private static func boxes(_ line: InkLine, span: ClosedRange<Int>, reading: Int, wordCount: Int) -> [InkBox] {
        let aligned = reading == 0 || wordCount == line.wordBoxes.count
        if aligned, span.upperBound < line.wordBoxes.count {
            let found = line.wordBoxes[span].compactMap { $0 }
            if found.count == span.count {
                return found.map { $0.padded(padding) }
            }
        }
        return [line.box.padded(padding)]
    }
}
