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
