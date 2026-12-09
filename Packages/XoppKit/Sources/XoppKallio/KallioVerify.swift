import Foundation
import XoppCore

/// Whether a converted `.kallio`, re-opened, holds what the original document held. A migration
/// keeps the original unless this says yes.
public enum KallioVerify {
    /// Stroke points may move by the file's rounding to hundredths of a point.
    public static let pointTolerance = 0.006
    /// Widths and pressures are stored in thousandths.
    private static let widthTolerance = 0.001
    private static let exact = 0.000_001

    public static func matches(original: XoppDocument, reopened: XoppDocument) -> Bool {
        mismatch(original: original, reopened: reopened) == nil
    }

    /// The first difference, or nil. Loads every page of both documents.
    public static func mismatch(original: XoppDocument, reopened: XoppDocument) -> String? {
        guard original.pages.count == reopened.pages.count else {
            return "page count \(original.pages.count) != \(reopened.pages.count)"
        }
        let whiteboard = original.isWhiteboard
        for (index, pair) in zip(original.pages, reopened.pages).enumerated() {
            if let found = autoreleasepool(invoking: { pageMismatch(pair.0, pair.1, whiteboard: whiteboard) }) {
                return "page \(index + 1): \(found)"
            }
        }
        return nil
    }

    private static func pageMismatch(_ a: Page, _ b: Page, whiteboard: Bool) -> String? {
        if let damage = b.damage { return "damaged: \(damage)" }
        var sameSize = close(a.width, b.width, pointTolerance) && close(a.height, b.height, pointTolerance)
        if !sameSize, whiteboard {
            // A whiteboard is stored at the size of its content.
            let saved = Whiteboard.savedSize(a, measure: XoppWriter.boardTextMeasure)
            sameSize = close(saved.width, b.width, pointTolerance) && close(saved.height, b.height, pointTolerance)
        }
        if !sameSize { return "size \(a.width)x\(a.height) != \(b.width)x\(b.height)" }
        if !same(a.background, b.background) { return "background" }

        // A page with no layer comes back with one empty layer.
        if a.layers.isEmpty {
            return b.layers.count <= 1 && b.layers.allSatisfy(\.elements.isEmpty) ? nil : "layer count"
        }
        guard a.layers.count == b.layers.count else { return "layer count" }
        for (layer, pair) in zip(a.layers, b.layers).enumerated() {
            if (pair.0.name ?? "") != (pair.1.name ?? "") { return "layer \(layer + 1) name" }
            guard pair.0.elements.count == pair.1.elements.count else { return "layer \(layer + 1) element count" }
            for (index, elements) in zip(pair.0.elements, pair.1.elements).enumerated() {
                if !same(elements.0, elements.1) {
                    return "layer \(layer + 1) element \(index + 1) (\(elements.0.kind))"
                }
            }
        }
        return nil
    }

    /// A PDF page's file name is stored with the PDF, not on each page, so only its number is compared.
    private static func same(_ a: Background, _ b: Background) -> Bool {
        switch (a, b) {
        case (.solid, .solid):
            return a == b
        case (.pdf(let left, _, _), .pdf(let right, _, _)):
            return left == right
        case (.pixmap(let left, _), .pixmap(let right, _)):
            return (left ?? "") == (right ?? "")
        default:
            return false
        }
    }

    private static func same(_ a: Element, _ b: Element) -> Bool {
        switch (a, b) {
        case (.stroke(let a), .stroke(let b)):
            return a.tool == b.tool && a.color == b.color && close(a.width, b.width, widthTolerance)
                && a.fill == b.fill && a.points.count == b.points.count
                && zip(a.points, b.points).allSatisfy { p, q in
                    close(p.x, q.x, pointTolerance) && close(p.y, q.y, pointTolerance)
                        // The last point of a stroke carries no pressure in the file.
                        && (close(p.z, q.z, widthTolerance) || (q.z == noPressure && p == a.points.last))
                }
        case (.text(let a), .text(let b)):
            return a.kind == b.kind && a.text == b.text && a.color == b.color && close(a.size, b.size, exact)
                && same(a.matrix, b.matrix) && (a.url ?? "") == (b.url ?? "")
        case (.image(let a), .image(let b)):
            return a.kind == b.kind && (a.latex ?? "") == (b.latex ?? "")
                && samePlace(a, b) && samePayload(a.payload, b.payload)
        case (.unknown(let a, _), .unknown(let b, _)):
            return a == b
        default:
            return false
        }
    }

    private static func samePlace(_ a: ImageBox, _ b: ImageBox) -> Bool {
        if let left = a.matrix { return b.matrix.map { same(left, $0) } ?? false }
        guard let left = a.legacy else { return b.matrix == nil && b.legacy == nil }
        guard let right = b.legacy else { return false }
        return close(left.left, right.left, exact) && close(left.top, right.top, exact)
            && close(left.right, right.right, exact) && close(left.bottom, right.bottom, exact)
    }

    /// PNG, JPEG and PDF pictures are stored as they are; any other kind is stored as PNG.
    private static func samePayload(_ a: PayloadRef, _ b: PayloadRef) -> Bool {
        let left = a.decodedData() ?? Data()
        let right = b.decodedData() ?? Data()
        if left == right { return true }
        let kept: [[UInt8]] = [[0x89, 0x50, 0x4E, 0x47], [0xFF, 0xD8, 0xFF], Array("%PDF".utf8)]
        if left.isEmpty || kept.contains(where: { left.starts(with: $0) }) { return false }
        return right.starts(with: kept[0])
    }

    private static func same(_ a: Matrix, _ b: Matrix) -> Bool {
        close(a.xx, b.xx, exact) && close(a.yx, b.yx, exact) && close(a.xy, b.xy, exact)
            && close(a.yy, b.yy, exact) && close(a.x, b.x, exact) && close(a.y, b.y, exact)
    }

    private static func close(_ a: Double, _ b: Double, _ tolerance: Double) -> Bool {
        abs(a - b) <= tolerance
    }
}
