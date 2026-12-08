import XoppCore

/// Turns hits on scanned PDF pages (keyed by PDF page number) into find matches on model pages.
public enum ScanFindResults {
    /// Every model page showing a hit's PDF page gets it, so a moved or duplicated page keeps its
    /// words. Boxes are stretched from the PDF page's displayed size onto the model page, the way
    /// PDF text hits are (`FindMerge`).
    public static func byPage(_ hits: [ScanMatch], pages: [Page]) -> [Int: [FindMatch]] {
        guard !hits.isEmpty else { return [:] }
        var byPdfPage: [Int: [ScanMatch]] = [:]
        for hit in hits { byPdfPage[hit.pdfPage, default: []].append(hit) }
        var out: [Int: [FindMatch]] = [:]
        for (index, page) in pages.enumerated() {
            guard case .pdf(let pdfPage, _, _) = page.background, let found = byPdfPage[pdfPage] else { continue }
            out[index] = found.map { hit in
                let sx = hit.pageSize.width > 0 ? page.width / hit.pageSize.width : 1
                let sy = hit.pageSize.height > 0 ? page.height / hit.pageSize.height : 1
                return FindMatch(
                    page: index,
                    boxes: hit.match.boxes.map { box in
                        Box(
                            minX: box.x * sx,
                            minY: box.y * sy,
                            maxX: (box.x + box.width) * sx,
                            maxY: (box.y + box.height) * sy
                        )
                    },
                    source: .scan,
                    snippet: InkFindResults.snippet(hit.match)
                )
            }
        }
        return out
    }
}
