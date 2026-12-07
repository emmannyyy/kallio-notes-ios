import XoppCore

/// Puts the matches of every source into one list: filtered, de-duplicated, ordered and grouped.
public enum FindMerge {
    /// Boxes of two sources overlapping by more than this share of the smaller one are one hit.
    public static let duplicateOverlap = 0.6

    /// All matches of `pages`, in page order then reading order. `pdf` is keyed by PDF page
    /// number; `extra` holds further matches by model page (handwriting and scans, later stages).
    public static func matches(
        pages: [Page],
        pdf: [Int: FindPdf.PageHits],
        query: String,
        filter: FindFilter = .all,
        extra: [Int: [FindMatch]] = [:]
    ) -> [FindMatch] {
        guard !query.isEmpty else { return [] }
        var out: [FindMatch] = []
        for (index, page) in pages.enumerated() {
            var onPage: [FindMatch] = []
            if filter.allows(.pdf), case .pdf(let pdfPage, _, _) = page.background, let found = pdf[pdfPage] {
                let sx = found.width > 0 ? page.width / found.width : 1
                let sy = found.height > 0 ? page.height / found.height : 1
                for hit in found.hits {
                    let boxes = hit.boxes.map {
                        Box(minX: $0.minX * sx, minY: $0.minY * sy, maxX: $0.maxX * sx, maxY: $0.maxY * sy)
                    }
                    onPage.append(FindMatch(page: index, boxes: boxes, source: .pdf, snippet: hit.snippet))
                }
            }
            if filter.allows(.typed) {
                onPage += FindTyped.matches(on: page, index: index, query: query)
            }
            for var match in extra[index] ?? [] where filter.allows(match.source) {
                match.page = index
                onPage.append(match)
            }
            out += arrange(onPage)
        }
        return out
    }

    /// One page's matches: duplicates across sources removed, then reading order.
    public static func arrange(_ matches: [FindMatch]) -> [FindMatch] {
        guard matches.count > 1 else { return matches }
        let kept = deduplicate(matches)
        return readingOrder(kept.map(\.boxes)).map { kept[$0] }
    }

    /// Drops a match that sits on top of one from a better source (spec §5). Each kept match
    /// absorbs at most one match per other source, so a large text box laid over several words
    /// never swallows them all.
    public static func deduplicate(_ matches: [FindMatch]) -> [FindMatch] {
        guard Set(matches.map(\.source)).count > 1 else { return matches }
        let byRank = matches.indices.sorted { (matches[$0].source.rank, $0) < (matches[$1].source.rank, $1) }
        var kept: [Int] = []
        var absorbed: [Int: Set<FindSource>] = [:]
        var dropped = Set<Int>()
        for index in byRank {
            let match = matches[index]
            let twin = kept.first { other in
                matches[other].source != match.source
                    && absorbed[other]?.contains(match.source) != true
                    && overlaps(matches[other].boxes, match.boxes)
            }
            if let twin {
                absorbed[twin, default: []].insert(match.source)
                dropped.insert(index)
            } else {
                kept.append(index)
            }
        }
        return matches.indices.filter { !dropped.contains($0) }.map { matches[$0] }
    }

    static func overlaps(_ a: [Box], _ b: [Box]) -> Bool {
        a.contains { first in
            b.contains { second in overlapShare(first, second) > duplicateOverlap }
        }
    }

    /// Intersection area as a share of the smaller box.
    public static func overlapShare(_ a: Box, _ b: Box) -> Double {
        let width = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let height = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        guard width > 0, height > 0 else { return 0 }
        let smaller = min((a.maxX - a.minX) * (a.maxY - a.minY), (b.maxX - b.minX) * (b.maxY - b.minY))
        return smaller > 0 ? width * height / smaller : 0
    }

    /// Indices of `matches` (each one's boxes) top-to-bottom, then left-to-right. Matches whose
    /// first box centre falls inside the height of a line's first box are on that line.
    public static func readingOrder(_ matches: [[Box]]) -> [Int] {
        let firsts = matches.map { $0.first ?? Box(minX: 0, minY: 0, maxX: 0, maxY: 0) }
        let byTop = firsts.indices.sorted {
            (firsts[$0].minY, firsts[$0].minX, $0) < (firsts[$1].minY, firsts[$1].minX, $1)
        }
        var out: [Int] = []
        var line: [Int] = []
        var lineBottom = -Double.infinity
        func flush() {
            out += line.sorted { (firsts[$0].minX, $0) < (firsts[$1].minX, $1) }
            line = []
        }
        for index in byTop {
            let box = firsts[index]
            if !line.isEmpty, (box.minY + box.maxY) / 2 > lineBottom {
                flush()
            }
            if line.isEmpty { lineBottom = box.maxY }
            line.append(index)
        }
        flush()
        return out
    }

    /// One row per page that has matches. `matches` must be in page order (as `matches` returns).
    public static func rows(_ matches: [FindMatch]) -> [FindResultRow] {
        var out: [FindResultRow] = []
        for (index, match) in matches.enumerated() {
            if out.last?.page == match.page {
                out[out.count - 1].count += 1
            } else {
                out.append(FindResultRow(
                    page: match.page,
                    count: 1,
                    firstMatch: index,
                    snippet: match.snippet,
                    source: match.source
                ))
            }
        }
        return out
    }
}
