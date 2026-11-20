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
    png: Data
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
        latex: latex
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
        ts: existing.ts
    ))
}
