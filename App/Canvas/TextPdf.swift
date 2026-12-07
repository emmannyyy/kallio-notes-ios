import PDFKit
import UIKit
import XoppCore
import XoppRender

/// UI-test fixture (`-xwPdfText`): an A4 PDF whose pages carry real, selectable text, a
/// two-level outline (table of contents) and one internal link, so Find, the Outline panel and
/// PDF text selection can be tested without a bundled file.
enum TextPdf {
    /// Words on every page, so a query has one match per page ("momentum").
    static let shared = "Momentum is conserved in every collision."

    static func lines(page: Int) -> [String] {
        [
            "Chapter \(page + 1): Forces and motion",
            shared,
            "Page \(page + 1) worked example: a trolley of mass 2 kg.",
            "Go to page 1",
        ]
    }

    static func write(pageCount: Int, to url: URL) throws {
        let count = max(1, pageCount)
        let bounds = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { context in
            let font = UIFont.systemFont(ofSize: 18)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
            for page in 0..<count {
                context.beginPage()
                for (row, line) in lines(page: page).enumerated() {
                    (line as NSString).draw(at: CGPoint(x: 72, y: 96 + CGFloat(row) * 48), withAttributes: attributes)
                }
            }
        }
        guard let document = PDFDocument(data: data) else { throw PdfOpenError.unreadable }
        // Outline: one entry per page, the last one nested under the first.
        let root = PDFOutline()
        var entries: [PDFOutline] = []
        for index in 0..<count {
            guard let page = document.page(at: index) else { continue }
            let entry = PDFOutline()
            entry.label = "Chapter \(index + 1)"
            entry.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: a4Height))
            entries.append(entry)
        }
        if let first = entries.first {
            root.insertChild(first, at: 0)
            for (offset, entry) in entries.dropFirst().enumerated() {
                if offset == entries.count - 2, entries.count > 2 {
                    first.insertChild(entry, at: first.numberOfChildren)
                } else {
                    root.insertChild(entry, at: root.numberOfChildren)
                }
            }
        }
        document.outlineRoot = root
        // An internal link on the last line of every page after the first: jumps to page 1.
        if let target = document.page(at: 0) {
            for index in 1..<count {
                guard let page = document.page(at: index) else { continue }
                // Line 3 (0-based) is drawn at y = 96 + 3 × 48 from the top.
                let top = 96 + 3 * 48.0
                let rect = CGRect(x: 72, y: a4Height - top - 24, width: 140, height: 26)
                let link = PDFAnnotation(bounds: rect, forType: .link, withProperties: nil)
                link.destination = PDFDestination(page: target, at: CGPoint(x: 0, y: a4Height))
                page.addAnnotation(link)
            }
        }
        guard document.write(to: url) else { throw PdfOpenError.unreadable }
    }
}
