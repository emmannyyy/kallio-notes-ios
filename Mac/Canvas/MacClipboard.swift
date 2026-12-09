import AppKit
import ImageIO
import XoppCore
import XoppRender

/// The window's copy buffer: selected elements as the app's own XML under a private pasteboard
/// type, plus a PNG other apps can paste, plus reads of the system pasteboard's images and text.
/// The XML is what a second window (or the same one after a restart of the board) reads back, so
/// elements keep their exact geometry rather than the PNG's pixels.
final class MacClipboard {
    static let shared = MacClipboard()
    static let elementType = NSPasteboard.PasteboardType("com.studyszn.xournal.elements")

    private let pasteboard: NSPasteboard
    /// Elements copied by this window, as long as the pasteboard still holds them.
    private(set) var elements: [Element] = []
    /// Nil until `store(_:)` runs. A unique pasteboard starts at 0, so 0 is not "ours".
    private var storedChangeCount: Int?
    /// Base PNG size budget: the exported sprite stays small enough to paste quickly.
    private static let pngPixelBudget = 4_000_000.0

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// Another app (or another window) copied after `store`.
    var pasteboardChanged: Bool {
        storedChangeCount != pasteboard.changeCount
    }

    /// The pasteboard's change count, so a caller can tell one copy from the next.
    var changeCount: Int { pasteboard.changeCount }

    /// True when the system pasteboard holds something this window did not put there: element
    /// XML from another window, an image, or plain text. It never reads the data, so AppKit does
    /// not prompt.
    var hasExternalPasteContent: Bool {
        if !pasteboardChanged && !elements.isEmpty { return false }
        let types: [NSPasteboard.PasteboardType] = [
            Self.elementType,
            .png,
            NSPasteboard.PasteboardType("public.jpeg"),
            .tiff,
            .string,
        ]
        return pasteboard.availableType(from: types) != nil
    }

    // MARK: Store

    /// Serialises the elements as `<clipboard>` XML and renders them to a transparent PNG.
    func store(_ elements: [Element]) {
        self.elements = elements
        guard !elements.isEmpty else {
            storedChangeCount = pasteboard.changeCount
            return
        }
        let root = XmlElement(name: "clipboard", children: elements.map { .element(elementToNode($0)) })
        let xml = serializeXml(XmlDocument(declaration: nil, root: root))
        let pasteboard = self.pasteboard
        pasteboard.clearContents()
        pasteboard.setData(xml, forType: Self.elementType)
        if let png = pngData(elements) {
            pasteboard.setData(png, forType: .png)
        }
        storedChangeCount = pasteboard.changeCount
    }

    func clear() {
        elements = []
        storedChangeCount = pasteboard.changeCount
    }

    // MARK: Pasteboard reads

    /// Element XML left on the pasteboard by this app (usually another window). Nil when absent
    /// or unreadable. Never gated on `elements`: a fresh copy in this process must still parse.
    func pasteboardElements() -> [Element]? {
        guard let data = pasteboard.data(forType: Self.elementType),
              let document = try? parseXml(data) else { return nil }
        let parsed = document.root.children.compactMap(\.element).compactMap { try? parseElement($0) }
        return parsed.isEmpty ? nil : parsed
    }

    /// An image from another app, decoded upright and capped at 2400 px on its long edge.
    /// Returns PNG data and the pixel size actually decoded.
    func externalImageData() -> (data: Data, width: Int, height: Int)? {
        let types: [NSPasteboard.PasteboardType] = [.png, NSPasteboard.PasteboardType("public.jpeg"), .tiff]
        guard let type = pasteboard.availableType(from: types),
              let data = pasteboard.data(forType: type),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let sourceWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let sourceHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              sourceWidth > 0, sourceHeight > 0 else { return nil }
        // Refuse a pixel bomb from the header before decoding anything.
        guard isDecodableImageSize(width: Double(sourceWidth), height: Double(sourceHeight)) else { return nil }
        let capped = cappedImagePixels(width: sourceWidth, height: sourceHeight, maxEdge: 2400)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(capped.width, capped.height),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return (png, image.width, image.height)
    }

    /// Plain text from another app. Nil when empty, so an empty string is not pasted.
    func externalText() -> String? {
        guard let text = pasteboard.string(forType: .string) else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    // MARK: PNG

    private func pngData(_ elements: [Element]) -> Data? {
        let boxes = elements.compactMap { elementBox($0, measure: measureTextBox) }
        guard let box = unionBox(boxes) else { return nil }
        let region = expandBox(box, 12)
        let width = max(1, region.maxX - region.minX)
        let height = max(1, region.maxY - region.minY)
        let area = max(width * height, 1)
        let scale = min(2.0, (Self.pngPixelBudget / area).squareRoot())
        let pixelWidth = max(1, Int(ceil(width * scale)))
        let pixelHeight = max(1, Int(ceil(height * scale)))
        guard let bitmap = BitmapContext(width: pixelWidth, height: pixelHeight) else { return nil }
        // The background is not painted, so any valid background value does.
        let snapshot = PageSnapshot(
            width: width,
            height: height,
            background: .solid(color: white, style: "plain", config: ""),
            revision: 0,
            layers: [elements]
        )
        PageRenderer.render(
            snapshot: snapshot,
            region: CGRect(x: region.minX, y: region.minY, width: width, height: height),
            scale: scale,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            paintBackground: false
        )
        guard let image = bitmap.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
