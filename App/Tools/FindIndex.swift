import Foundation
import PDFKit
import XoppCore
import XoppRender

/// One find match: the model page it is on and its boxes in page points (top-left origin).
/// A match across PDF lines has one box per line.
struct FindMatch: Equatable {
    var page: Int
    var boxes: [Box]
}

/// Find in the document (web `src/search/pdfText.ts`). The PDF's text is searched with PDFKit
/// on a background queue, per PDF page number (not per model page), so a moved or duplicated
/// page still finds its own text. Typed text boxes are searched live from the model.
final class FindIndex {
    /// PDF matches per PDF page number, in page space already mapped to a top-left box of the
    /// page's rotated crop size (`size`), before it is stretched onto a model page.
    struct PdfHits {
        var boxes: [[Box]]
        var width: Double
        var height: Double
    }

    private let queue = DispatchQueue(label: "xournal.find-index", qos: .userInitiated)
    private var document: PDFDocument?
    private var documentURL: URL?
    private var generation = 0
    /// True once the attached PDF is known to have no text layer at all.
    private(set) var pdfIsScan = false

    /// The background PDF was replaced (its file may keep its path): read it again.
    func invalidate() {
        queue.async { [weak self] in
            self?.document = nil
            self?.documentURL = nil
        }
        pdfIsScan = false
    }

    /// The query as searched: lower case, runs of white space as one space, trimmed.
    static func normalize(_ query: String) -> String {
        query.lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Search the PDF at `url` for `query` (already normalized). `done` runs on the main queue
    /// with the hits per PDF page index, unless a newer search started meanwhile.
    func searchPdf(url: URL?, query: String, done: @escaping ([Int: PdfHits]) -> Void) {
        generation += 1
        let token = generation
        guard let url, !query.isEmpty else {
            done([:])
            return
        }
        queue.async { [weak self] in
            guard let self else { return }
            let hits = self.pdfHits(url: url, query: query)
            DispatchQueue.main.async {
                guard token == self.generation else { return }
                done(hits)
            }
        }
    }

    /// Runs on `queue`.
    private func pdfHits(url: URL, query: String) -> [Int: PdfHits] {
        if documentURL != url {
            document = PDFDocument(url: url)
            documentURL = url
            if let document {
                var anyText = false
                for index in 0..<document.pageCount {
                    if let text = document.page(at: index)?.string,
                       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        anyText = true
                        break
                    }
                }
                let scan = !anyText
                DispatchQueue.main.async { self.pdfIsScan = scan }
            }
        }
        guard let document else { return [:] }
        var out: [Int: PdfHits] = [:]
        for selection in document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive]) {
            guard let page = selection.pages.first else { continue }
            let index = document.index(for: page)
            guard let pageRef = page.pageRef else { continue }
            let size = Self.rotatedCropSize(pageRef)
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
            var entry = out[index] ?? PdfHits(boxes: [], width: Double(size.width), height: Double(size.height))
            entry.boxes.append(boxes)
            out[index] = entry
        }
        return out
    }

    static func rotatedCropSize(_ page: CGPDFPage) -> CGSize {
        let box = page.getBoxRect(.cropBox)
        let turns = ((Int(page.rotationAngle) % 360) + 360) % 360 / 90
        return turns % 2 == 1 ? CGSize(width: box.height, height: box.width) : box.size
    }

    /// Typed text boxes on `page` (visible layers) containing `query` (normalized): one box each.
    static func typedMatches(_ page: Page, query: String) -> [[Box]] {
        guard !query.isEmpty else { return [] }
        var out: [[Box]] = []
        for layer in page.layers where layer.visible {
            for element in layer.elements {
                guard case .text(let box) = element else { continue }
                guard normalize(box.text).contains(query) else { continue }
                if let bounds = elementBox(element, measure: measureTextBox) {
                    out.append([bounds])
                }
            }
        }
        return out
    }

    /// All matches in model page order: each page's PDF text (by PDF page number), then its typed text.
    static func matches(pages: [Page], pdf: [Int: PdfHits], query: String) -> [FindMatch] {
        guard !query.isEmpty else { return [] }
        var out: [FindMatch] = []
        for (index, page) in pages.enumerated() {
            if case .pdf(let pdfPage, _, _) = page.background, let hits = pdf[pdfPage] {
                let sx = hits.width > 0 ? page.width / hits.width : 1
                let sy = hits.height > 0 ? page.height / hits.height : 1
                for boxes in hits.boxes {
                    out.append(FindMatch(page: index, boxes: boxes.map {
                        Box(minX: $0.minX * sx, minY: $0.minY * sy, maxX: $0.maxX * sx, maxY: $0.maxY * sy)
                    }))
                }
            }
            for boxes in typedMatches(page, query: query) {
                out.append(FindMatch(page: index, boxes: boxes))
            }
        }
        return out
    }
}
