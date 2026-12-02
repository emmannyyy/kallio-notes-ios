import UIKit
import UniformTypeIdentifiers
import XoppCore

/// In-app elements, plus a private pasteboard type (their XML) and a PNG other apps can paste.
/// Images already on the system pasteboard can be read back.
final class ClipboardService {
    static let shared = ClipboardService()
    static let elementType = "com.studyszn.xournal.elements"

    private(set) var elements: [Element] = []
    private var storedChangeCount = 0

    /// Another app copied after `store`. The system pasteboard then wins over the in-app board.
    var pasteboardChanged: Bool {
        UIPasteboard.general.changeCount != storedChangeCount
    }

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
        storedChangeCount = UIPasteboard.general.changeCount
    }

    func clear() {
        elements = []
    }

    /// A picture from the system pasteboard. Nil while the in-app copy is still the latest item.
    /// The `UIImage` keeps EXIF orientation; the caller draws it upright and caps the long edge.
    func externalImage() -> UIImage? {
        let board = UIPasteboard.general
        if !elements.isEmpty && board.changeCount == storedChangeCount { return nil }
        if let image = board.image { return image }
        if let data = board.data(forPasteboardType: UTType.png.identifier) ?? board.data(forPasteboardType: UTType.jpeg.identifier),
           let image = UIImage(data: data) {
            return image
        }
        return nil
    }

    /// Plain text from the system pasteboard. Nil while the in-app copy is still the latest item.
    func externalText() -> String? {
        let board = UIPasteboard.general
        if !elements.isEmpty && board.changeCount == storedChangeCount { return nil }
        guard let text = board.string else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    /// True when the system pasteboard has elements, an image, or plain text from outside the app.
    /// Uses non-reading checks so iOS does not prompt for paste permission until the user pastes.
    var hasExternalPasteContent: Bool {
        let board = UIPasteboard.general
        if !elements.isEmpty && board.changeCount == storedChangeCount { return false }
        if board.hasImages || board.hasStrings { return true }
        return board.contains(pasteboardTypes: [Self.elementType, UTType.png.identifier, UTType.jpeg.identifier])
    }

    /// Element XML left on the pasteboard when this notebook has no in-app copy.
    /// Prefer this over the low-quality PNG written next to it.
    func pasteboardElements() -> [Element]? {
        guard elements.isEmpty else { return nil }
        let board = UIPasteboard.general
        let data: Data?
        if let raw = board.data(forPasteboardType: Self.elementType) {
            data = raw
        } else if let text = board.value(forPasteboardType: Self.elementType) as? String {
            data = Data(text.utf8)
        } else if let stored = board.value(forPasteboardType: Self.elementType) as? Data {
            data = stored
        } else {
            data = nil
        }
        guard let data, let document = try? parseXml(data) else { return nil }
        let parsed = document.root.children.compactMap(\.element).compactMap { try? parseElement($0) }
        return parsed.isEmpty ? nil : parsed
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
