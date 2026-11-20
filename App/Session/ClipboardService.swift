import UIKit
import UniformTypeIdentifiers
import XoppCore

/// In-app elements, plus a private pasteboard type (their XML) and a PNG other apps can paste.
/// Images already on the system pasteboard can be read back.
final class ClipboardService {
    static let shared = ClipboardService()
    static let elementType = "com.studyszn.xournal.elements"

    private(set) var elements: [Element] = []

    func store(_ elements: [Element]) {
        self.elements = elements
        guard !elements.isEmpty else { return }
        let root = XmlElement(
            name: "clipboard",
            children: elements.map { .element(elementToNode($0)) }
        )
        let xml = serializeXml(XmlDocument(declaration: nil, root: root))
        var item: [String: Any] = [Self.elementType: xml]
        if let png = pngData(elements) {
            item[UTType.png.identifier] = png
        }
        UIPasteboard.general.setItems([item], options: [:])
    }

    func clear() {
        elements = []
    }

    /// A PNG or JPEG from another app. Nil when the only image is one we just wrote for our own elements.
    func externalImage() -> (data: Data, pixels: CGSize)? {
        guard elements.isEmpty else { return nil }
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: UTType.png.identifier) ?? board.data(forPasteboardType: UTType.jpeg.identifier),
           let image = UIImage(data: data),
           let cg = image.cgImage {
            return (data, CGSize(width: cg.width, height: cg.height))
        }
        if let image = board.image, let cg = image.cgImage, let data = image.pngData() {
            return (data, CGSize(width: cg.width, height: cg.height))
        }
        return nil
    }

    private func pngData(_ elements: [Element]) -> Data? {
        let boxes = elements.compactMap { elementBox($0, measure: { _ in TextSize(width: 40, height: 20) }) }
        guard let box = unionBox(boxes) else { return nil }
        let width = max(1, box.maxX - box.minX)
        let height = max(1, box.maxY - box.minY)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { ctx in
            ctx.cgContext.translateBy(x: CGFloat(-box.minX), y: CGFloat(-box.minY))
            ctx.cgContext.setStrokeColor(UIColor.black.cgColor)
            for element in elements {
                guard let stroke = element.stroke, stroke.points.count >= 2 else { continue }
                ctx.cgContext.setLineWidth(CGFloat(max(stroke.width, 1)))
                ctx.cgContext.move(to: CGPoint(x: stroke.points[0].x, y: stroke.points[0].y))
                for point in stroke.points.dropFirst() {
                    ctx.cgContext.addLine(to: CGPoint(x: point.x, y: point.y))
                }
                ctx.cgContext.strokePath()
            }
        }
        return image.pngData()
    }
}
