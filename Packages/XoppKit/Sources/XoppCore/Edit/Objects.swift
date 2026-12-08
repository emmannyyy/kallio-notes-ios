import Foundation

/// New text and formulas. Port of `edit/objects.ts`.

/// `<text>` at `(x, y)`, the top of the box. Colour is stored opaque, as the web writes it.
public func createText(x: Double, y: Double, text: String, font: String, size: Double, color: Rgba) -> Element {
    .text(TextBox(
        kind: .text,
        font: font,
        size: size,
        color: Rgba(r: color.r, g: color.g, b: color.b, a: 255),
        matrix: .translation(x: x, y: y),
        text: text,
        align: .left,
        justify: false
    ))
}

/// A new text box. Empty text is not an edit: the caller writes nothing.
public func placedText(x: Double, y: Double, text: String, font: String, size: Double, color: Rgba) -> Element? {
    if text.isEmpty { return nil }
    return createText(x: x, y: y, text: text, font: font, size: size, color: color)
}

/// Axis-aligned `<teximage>` in the shape Xournal++ 1.2.7 writes.
/// `natural_size` is the PNG pixel size. The frame is the preview size in points.
public func createTexImage(
    latex: String,
    left: Double,
    top: Double,
    cssWidth: Double,
    cssHeight: Double,
    pngWidth: Double,
    pngHeight: Double,
    png: Data,
    id: UInt64 = newElementId()
) -> Element {
    .image(ImageBox(
        kind: .teximage,
        matrix: nil,
        legacy: LegacyFrame(
            left: left,
            top: top,
            right: left + cssWidth,
            bottom: top + cssHeight,
            naturalWidth: pngWidth,
            naturalHeight: pngHeight
        ),
        payload: PayloadRef(XmlText(png.base64EncodedString())),
        latex: latex,
        id: id
    ))
}

/// Largest source picture that is decoded at all (a 108 MP camera photo fits). Downsampling still
/// reads every source pixel, so a small file declaring a huge size is refused from its header.
public let maxDecodableImagePixels = 120_000_000

public func isDecodableImageSize(width: Double, height: Double) -> Bool {
    width * height <= Double(maxDecodableImagePixels)
}

/// Pixel size of an inserted photo. The long edge stays at most `maxEdge` so a camera
/// picture does not land in the file as a 25–40 MB PNG. Port of the size cap used with
/// `createImage` (`edit/objects.ts`): the frame is fitted on the page, the bytes are this size.
public func cappedImagePixels(width: Int, height: Int, maxEdge: Int = 2400) -> (width: Int, height: Int) {
    let w = max(1, width)
    let h = max(1, height)
    let long = max(w, h)
    guard long > maxEdge, maxEdge > 0 else { return (w, h) }
    let scale = Double(maxEdge) / Double(long)
    return (
        width: max(1, Int((Double(w) * scale).rounded())),
        height: max(1, Int((Double(h) * scale).rounded()))
    )
}

/// Whether any text box in the document has a wrap width (newer Xournal++ files). TXT-05: only
/// such files get a new box's `wrap` attribute; elsewhere the wraps are baked in as newlines.
/// Only loaded pages are looked at, so asking does not load a lazy notebook.
public func usesWrap(_ document: XoppDocument) -> Bool {
    document.pages.contains { page in
        page.isLoaded && page.layers.contains { layer in
            layer.elements.contains { element in
                if case .text(let box) = element { return box.wrap != nil }
                return false
            }
        }
    }
}

/// `revisedText` with a new wrap width (`nil` drops it). TXT-05.
public func revisedText(_ existing: TextBox, text: String, font: String, size: Double, color: Rgba, wrap: Double?) -> Element? {
    if text.isEmpty { return nil }
    return .text(TextBox(
        kind: existing.kind,
        font: font,
        size: size,
        color: Rgba(r: color.r, g: color.g, b: color.b, a: 255),
        matrix: existing.matrix,
        text: text,
        wrap: wrap,
        align: existing.align,
        justify: existing.justify,
        url: existing.url,
        fn: existing.fn,
        ts: existing.ts,
        id: existing.id
    ))
}

/// The element that replaces `existing` after an edit. `nil` means the box was cleared
/// and the caller removes it. Font, size and colour change; the matrix and the wrap stay.
public func revisedText(_ existing: TextBox, text: String, font: String, size: Double, color: Rgba) -> Element? {
    if text.isEmpty { return nil }
    return .text(TextBox(
        kind: existing.kind,
        font: font,
        size: size,
        color: Rgba(r: color.r, g: color.g, b: color.b, a: 255),
        matrix: existing.matrix,
        text: text,
        wrap: existing.wrap,
        align: existing.align,
        justify: existing.justify,
        url: existing.url,
        fn: existing.fn,
        ts: existing.ts,
        id: existing.id
    ))
}
