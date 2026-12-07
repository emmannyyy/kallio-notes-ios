import CoreGraphics
import Foundation
import PDFKit
import XoppCore

/// PDF text-layer search (web `src/search/pdfText.ts`), per PDF page number (not per model page),
/// so a moved or duplicated page still finds its own text.
public enum FindPdf {
    public struct Hit: Equatable, Sendable {
        /// One box per line of the match, in the page's rotated crop space (top-left origin).
        public var boxes: [Box]
        /// Only the first hit of a page (reading order) carries one: that is what the list shows.
        public var snippet: FindSnippet?

        public init(boxes: [Box], snippet: FindSnippet? = nil) {
            self.boxes = boxes
            self.snippet = snippet
        }
    }

    /// The hits of one PDF page and the size their boxes are measured in, before they are
    /// stretched onto a model page.
    public struct PageHits: Equatable, Sendable {
        public var hits: [Hit]
        public var width: Double
        public var height: Double

        public init(hits: [Hit], width: Double, height: Double) {
            self.hits = hits
            self.width = width
            self.height = height
        }
    }

    public static func rotatedCropSize(_ page: CGPDFPage) -> CGSize {
        let box = page.getBoxRect(.cropBox)
        let turns = ((Int(page.rotationAngle) % 360) + 360) % 360 / 90
        return turns % 2 == 1 ? CGSize(width: box.height, height: box.width) : box.size
    }

    /// True when no page of the PDF has a text layer.
    public static func isScan(_ document: PDFDocument) -> Bool {
        for index in 0..<document.pageCount {
            if let text = document.page(at: index)?.string,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }
        }
        return true
    }

    /// PDFKit never matches a space against a line break, so a phrase that wraps would be missed:
    /// search again with each space (up to the sixth) as the break.
    static func phrases(_ query: String) -> [String] {
        let spaces = query.indices.filter { query[$0] == " " }.prefix(6)
        return [query] + spaces.map { query.replacingCharacters(in: $0...$0, with: "\n") }
    }

    /// Hits per PDF page index for `query` (already normalized).
    public static func search(_ document: PDFDocument, query: String) -> [Int: PageHits] {
        guard !query.isEmpty else { return [:] }
        var found: [Int: PageHits] = [:]
        var selections: [Int: [PDFSelection]] = [:]
        let all = phrases(query).flatMap {
            document.findString($0, withOptions: [.caseInsensitive, .diacriticInsensitive])
        }
        for selection in all {
            guard let page = selection.pages.first else { continue }
            let index = document.index(for: page)
            guard let pageRef = page.pageRef else { continue }
            let size = rotatedCropSize(pageRef)
            guard size.width > 0, size.height > 0 else { continue }
            // The renderer's own mapping (PdfBackdropRenderer): crop box into (0, 0, w, h), y up.
            let transform = pageRef.getDrawingTransform(
                .cropBox,
                rect: CGRect(origin: .zero, size: size),
                rotate: 0,
                preserveAspectRatio: true
            )
            var boxes: [Box] = []
            for line in selection.selectionsByLine() {
                let rect = line.bounds(for: page).applying(transform)
                guard rect.width > 0, rect.height > 0 else { continue }
                boxes.append(Box(
                    minX: Double(rect.minX),
                    minY: Double(size.height - rect.maxY),
                    maxX: Double(rect.maxX),
                    maxY: Double(size.height - rect.minY)
                ))
            }
            guard !boxes.isEmpty else { continue }
            var entry = found[index] ?? PageHits(hits: [], width: Double(size.width), height: Double(size.height))
            entry.hits.append(Hit(boxes: boxes))
            found[index] = entry
            selections[index, default: []].append(selection)
        }
        // A snippet is only worked out for each page's first hit: a common word can match
        // thousands of times and the list shows one row per page.
        for (index, entry) in found {
            let order = FindMerge.readingOrder(entry.hits.map(\.boxes))
            guard let first = order.first, let page = document.page(at: index) else { continue }
            found[index]?.hits[first].snippet = snippet(for: selections[index]![first], on: page, query: query)
        }
        return found
    }

    /// The text around a selection: 30 characters each way, cleaned and cut to about 60.
    static func snippet(for selection: PDFSelection, on page: PDFPage, query: String) -> FindSnippet {
        guard let head = selection.copy() as? PDFSelection, let wide = selection.copy() as? PDFSelection else {
            return FindSnippets.make(selection.string ?? query, query: query)
        }
        head.extend(atStart: 30)
        wide.extend(atStart: 30)
        wide.extend(atEnd: 30)
        let match = FindSnippets.clean(selection.string ?? query)
        // Where the match should sit inside the widened text, for words that repeat nearby.
        let expected = max(0, FindSnippets.clean(head.string ?? "").count - match.count)
        return FindSnippets.make(
            wide.string ?? match,
            query: match,
            near: expected,
            options: [.caseInsensitive, .diacriticInsensitive]
        )
    }
}
