import Foundation
import XoppCore

/// Turns handwriting hits (keyed by page content) into find matches on model pages.
public enum InkFindResults {
    /// `keys[i]` is the content key of model page `i`, or `nil` when it is not known yet. A
    /// duplicated page has the same key as its source, so a hit shows on both.
    public static func byPage(_ hits: [InkMatch], keys: [String?]) -> [Int: [FindMatch]] {
        guard !hits.isEmpty else { return [:] }
        var byKey: [String: [InkMatch]] = [:]
        for hit in hits { byKey[hit.pageKey, default: []].append(hit) }
        var out: [Int: [FindMatch]] = [:]
        for (page, key) in keys.enumerated() {
            guard let key, let found = byKey[key] else { continue }
            out[page] = found.map { hit in
                FindMatch(page: page, boxes: hit.boxes.map(box), source: .handwriting, snippet: snippet(hit))
            }
        }
        return out
    }

    static func box(_ ink: InkBox) -> Box {
        Box(minX: ink.x, minY: ink.y, maxX: ink.x + ink.width, maxY: ink.y + ink.height)
    }

    /// The recognised line cut to snippet length. `InkMatch.snippetMatch` counts characters;
    /// `FindSnippet.highlight` counts UTF-16 units.
    public static func snippet(_ hit: InkMatch) -> FindSnippet {
        let text = hit.snippet
        let lower = max(0, min(hit.snippetMatch.lowerBound, text.count))
        let upper = max(lower, min(hit.snippetMatch.upperBound, text.count))
        let start = text.index(text.startIndex, offsetBy: lower)
        let end = text.index(start, offsetBy: upper - lower)
        return FindSnippets.cut(text, around: start..<end)
    }
}
