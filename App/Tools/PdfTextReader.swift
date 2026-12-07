import PDFKit
import UIKit
import XoppCore

/// The Select tool's PDF access (web `src/search/readText.ts`): hit-testing text and links, and
/// selecting text, in model page points. Uses the renderer's own mapping (crop box drawn into
/// its rotated size, then stretched onto the model page), so boxes sit exactly over the text.
final class PdfTextReader {
    private(set) var url: URL?
    private(set) var document: PDFDocument?

    func load(url next: URL?) {
        guard next != url else { return }
        url = next
        document = next.flatMap { PDFDocument(url: $0) }
    }

    /// The background PDF was replaced (its file may keep its path).
    func invalidate() {
        url = nil
        document = nil
    }

    struct Placement {
        let pdfPage: PDFPage
        let pdfIndex: Int
        /// PDF page space → (0, 0, size) with y up.
        let transform: CGAffineTransform
        let size: CGSize
        let modelWidth: Double
        let modelHeight: Double

        /// A model page point (top-left origin) in PDF page space.
        func pdfPoint(_ x: Double, _ y: Double) -> CGPoint {
            let sx = modelWidth > 0 ? Double(size.width) / modelWidth : 1
            let sy = modelHeight > 0 ? Double(size.height) / modelHeight : 1
            let local = CGPoint(x: x * sx, y: Double(size.height) - y * sy)
            return local.applying(transform.inverted())
        }

        /// A PDF page-space rect as a model page box.
        func modelBox(_ rect: CGRect) -> Box {
            let r = rect.applying(transform)
            let sx = Double(size.width) > 0 ? modelWidth / Double(size.width) : 1
            let sy = Double(size.height) > 0 ? modelHeight / Double(size.height) : 1
            return Box(
                minX: Double(r.minX) * sx,
                minY: (Double(size.height) - Double(r.maxY)) * sy,
                maxX: Double(r.maxX) * sx,
                maxY: (Double(size.height) - Double(r.minY)) * sy
            )
        }
    }

    func placement(for page: Page) -> Placement? {
        guard case .pdf(let index, _, _) = page.background,
              let document, let pdfPage = document.page(at: index),
              let ref = pdfPage.pageRef else { return nil }
        let size = FindIndex.rotatedCropSize(ref)
        guard size.width > 0, size.height > 0 else { return nil }
        let transform = ref.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true)
        return Placement(pdfPage: pdfPage, pdfIndex: index, transform: transform, size: size, modelWidth: page.width, modelHeight: page.height)
    }

    /// True when a model point is on (or within `grab` PDF points of) a character.
    private func hasText(_ placement: Placement, x: Double, y: Double, grab: CGFloat = 3) -> Bool {
        // `characterIndex(at:)` answers with the nearest character even far from any text:
        // the point must be inside that character's box.
        let point = placement.pdfPoint(x, y)
        let index = placement.pdfPage.characterIndex(at: point)
        guard index >= 0 else { return false }
        let box = placement.pdfPage.characterBounds(at: index)
        return !box.isEmpty && box.insetBy(dx: -grab, dy: -grab).contains(point)
    }

    /// The word under a model point, when the point is on text.
    func word(_ placement: Placement, x: Double, y: Double) -> PDFSelection? {
        guard hasText(placement, x: x, y: y),
              let word = placement.pdfPage.selectionForWord(at: placement.pdfPoint(x, y)),
              !(word.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return word
    }

    /// The text between two model points on one page.
    func selection(_ placement: Placement, from a: (Double, Double), to b: (Double, Double)) -> PDFSelection? {
        let start = placement.pdfPoint(a.0, a.1)
        let end = placement.pdfPoint(b.0, b.1)
        return placement.pdfPage.selection(from: start, to: end)
    }

    func boxes(_ selection: PDFSelection, _ placement: Placement) -> [Box] {
        selection.selectionsByLine().compactMap { line in
            let rect = line.bounds(for: placement.pdfPage)
            guard rect.width > 0, rect.height > 0 else { return nil }
            return placement.modelBox(rect)
        }
    }

    enum LinkTarget: Equatable {
        case page(Int)
        case url(URL)
    }

    struct PlacedLink {
        let box: Box
        let url: URL?
    }

    private func isLink(_ annotation: PDFAnnotation) -> Bool {
        let type = annotation.type ?? ""
        return type == "Link" || type == "/Link"
    }

    /// Every link on the page, in model page points.
    func links(_ placement: Placement) -> [PlacedLink] {
        placement.pdfPage.annotations.filter(isLink).map { annotation in
            PlacedLink(
                box: placement.modelBox(annotation.bounds),
                url: annotation.url ?? (annotation.action as? PDFActionURL)?.url
            )
        }
    }

    /// The link under a model point (4 pt slop), if any.
    func link(_ placement: Placement, x: Double, y: Double) -> LinkTarget? {
        let point = placement.pdfPoint(x, y)
        for annotation in placement.pdfPage.annotations.reversed() {
            guard isLink(annotation) else { continue }
            guard annotation.bounds.insetBy(dx: -4, dy: -4).contains(point) else { continue }
            if let page = annotation.destination?.page, let document {
                return .page(document.index(for: page))
            }
            if let action = annotation.action as? PDFActionGoTo, let page = action.destination.page, let document {
                return .page(document.index(for: page))
            }
            if let url = annotation.url ?? (annotation.action as? PDFActionURL)?.url {
                return .url(url)
            }
        }
        return nil
    }
}
