import CoreText
import Foundation
import XoppCore

struct LaidWord {
    var text: String
    var width: Double
}

struct LaidLine {
    var text: String
    var width: Double
    var justify: Bool
    var words: [LaidWord]
}

struct TextLayout {
    var lines: [LaidLine]
    var width: Double
    var lineH: Double
    var ascent: Double
    var font: CTFont
}

/// The box squiggle and hit-testing use. Layout stays inside the module.
public func measureTextBox(_ box: TextBox) -> TextSize {
    let laid = TextMeasure.measure(box)
    return TextSize(width: laid.width, height: laid.height)
}

/// What the on-page editor needs so its glyphs sit on the same baselines as `TextPainter`.
/// The PostScript name is the face `FontMap` draws with, bold included.
public struct TextEditorMetrics: Sendable {
    public var postScriptName: String
    public var ascent: Double
    public var lineHeight: Double
    public var width: Double
    public var height: Double

    public init(postScriptName: String, ascent: Double, lineHeight: Double, width: Double, height: Double) {
        self.postScriptName = postScriptName
        self.ascent = ascent
        self.lineHeight = lineHeight
        self.width = width
        self.height = height
    }
}

/// An empty string is measured as a single space, the same stand-in the web editor uses.
/// Width is at least `4 × size` (the web's 64 px box at a 16 px font, scaled back to points).
/// TXT-05: with a `wrap` width the box is laid out wrapped at it, as it will render.
public func textEditorMetrics(font: String, size: Double, text: String, wrap: Double? = nil) -> TextEditorMetrics {
    let sample = text.isEmpty ? " " : text
    let box = TextBox(
        kind: .text,
        font: font,
        size: size,
        color: black,
        matrix: .identity,
        text: sample,
        wrap: wrap
    )
    let laid = TextMeasure.layout(box)
    let measured = TextMeasure.measure(box)
    let face = CTFontCopyPostScriptName(laid.font) as String
    let width = max(size * 4, measured.width)
    let height = max(laid.lineH, measured.height)
    return TextEditorMetrics(
        postScriptName: face,
        ascent: laid.ascent,
        lineHeight: laid.lineH,
        width: width,
        height: height
    )
}

/// TXT-05: the text with its wraps at `wrap` points written in as line breaks (port of the web's
/// `bakeTextWraps`, Round 13d). Xournal++ 1.2.x stores no width, so a wrapped box keeps its lines
/// only as newlines. Same greedy rule as the renderer: a line breaks before a word that would pass
/// `wrap`, white space at a break is dropped, a word wider than `wrap` keeps its own line.
/// Existing line breaks are kept.
public func bakeTextWraps(font: String, size: Double, text: String, wrap: Double) -> String {
    let ctFont = FontMap.font(spec: font, size: size)
    return text.split(separator: "\n", omittingEmptySubsequences: false).map { paragraph -> String in
        var lines: [String] = []
        var current: [(text: String, space: Bool)] = []
        var width = 0.0
        for token in splitKeepingSpaces(String(paragraph)) where !token.isEmpty {
            let space = token.allSatisfy(isJSWhitespace)
            let tokenWidth = TextMeasure.measureWidth(token, font: ctFont)
            if !current.isEmpty, !space, width + tokenWidth > wrap {
                while let last = current.last, last.space { current.removeLast() }
                lines.append(current.map(\.text).joined())
                current = []
                width = 0
            }
            if space, current.isEmpty { continue }
            current.append((token, space))
            width += tokenWidth
        }
        if !current.isEmpty { lines.append(current.map(\.text).joined()) }
        return lines.joined(separator: "\n")
    }.joined(separator: "\n")
}

/// Width in points of one line of `text`, measured as `TextPainter` lays it out (tests and debug).
public func measureTextLine(font: String, size: Double, text: String) -> Double {
    TextMeasure.measureWidth(text, font: FontMap.font(spec: font, size: size))
}

/// Line breaks, wrapping, tabs and the box size. Port of `layoutText` / `measureTextBox`.
enum TextMeasure {
    static func measure(_ box: TextBox) -> (width: Double, height: Double, lineH: Double) {
        let laid = layout(box)
        let width = box.wrap != nil ? max(box.wrap ?? 0, laid.width) : laid.width
        let height = max(laid.lineH, Double(max(laid.lines.count, 1)) * laid.lineH)
        return (width, height, laid.lineH)
    }

    static func layout(_ box: TextBox) -> TextLayout {
        if let cached = LayoutStore.shared.layout(for: box) { return cached }
        let laid = compute(box)
        LayoutStore.shared.store(laid, for: box)
        return laid
    }

    private static func compute(_ box: TextBox) -> TextLayout {
        let parsed = FontMap.parse(box.font)
        let font = FontMap.font(spec: box.font, size: box.size)
        let fontPx = max(1, box.size)
        let metrics = PangoMetrics.lineMetrics(family: parsed.family, fontPx: fontPx)
            ?? PangoMetrics.fontMetrics(font)
        let spaceW = measureWidth(" ", font: font)
        let space = spaceW > 0 ? spaceW : box.size * 0.33
        let tabW = space * 8
        let wrap = box.wrap

        func expand(_ raw: String) -> String {
            if !raw.contains("\t") { return raw }
            var out = ""
            var x = 0.0
            for character in raw {
                if character == "\t" {
                    let next = (floor(x / tabW) + 1) * tabW
                    while x + space * 0.5 < next {
                        out.append(" ")
                        x += space
                    }
                } else {
                    out.append(character)
                    x += measureWidth(String(character), font: font)
                }
            }
            return out
        }

        var lines: [LaidLine] = []
        for paragraph in box.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let expanded = expand(paragraph)
            if wrap == nil {
                lines.append(LaidLine(
                    text: expanded,
                    width: measureWidth(expanded, font: font),
                    justify: false,
                    words: []
                ))
                continue
            }
            let limit = wrap ?? 0
            var tokens: [(text: String, width: Double, space: Bool)] = []
            for token in splitKeepingSpaces(expanded) where !token.isEmpty {
                let spaceToken = token.allSatisfy(isJSWhitespace)
                tokens.append((token, measureWidth(token, font: font), spaceToken))
            }
            if tokens.isEmpty {
                lines.append(LaidLine(text: "", width: 0, justify: false, words: []))
                continue
            }
            var current: [(text: String, width: Double, space: Bool)] = []
            var width = 0.0
            func flush(_ justify: Bool) {
                let text = current.map(\.text).joined()
                let content = current.filter { !$0.space }
                lines.append(LaidLine(
                    text: text,
                    width: measureWidth(text, font: font),
                    justify: justify,
                    words: content.map { LaidWord(text: $0.text, width: $0.width) }
                ))
                current = []
                width = 0
            }
            for token in tokens {
                if !current.isEmpty, !token.space, width + token.width > limit {
                    while let last = current.last, last.space { current.removeLast() }
                    flush(box.justify)
                }
                if token.space, current.isEmpty { continue }
                current.append(token)
                width += token.width
            }
            if !current.isEmpty { flush(false) }
        }

        var maxW = wrap ?? 0
        for line in lines { maxW = max(maxW, line.width) }
        return TextLayout(
            lines: lines,
            width: max(1, maxW),
            lineH: metrics.lineH,
            ascent: metrics.ascent,
            font: font
        )
    }

    static func measureWidth(_ text: String, font: CTFont) -> Double {
        if text.isEmpty { return 0 }
        let attributes = [kCTFontAttributeName: font] as CFDictionary
        let string = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attributes)
        guard let string else { return 0 }
        let line = CTLineCreateWithAttributedString(string)
        return Double(CTLineGetTypographicBounds(line, nil, nil, nil))
    }
}

/// `split(/(\s+)/)` — keeps the whitespace runs.
private func splitKeepingSpaces(_ text: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var currentSpace: Bool?
    for character in text {
        let space = isJSWhitespace(character)
        if let currentSpace, currentSpace != space {
            tokens.append(current)
            current = ""
        }
        currentSpace = space
        current.append(character)
    }
    if !current.isEmpty { tokens.append(current) }
    return tokens
}

/// JavaScript `\s`: the ASCII set plus the Unicode spaces ES2018 matches.
func isJSWhitespace(_ character: Character) -> Bool {
    guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else {
        return false
    }
    switch scalar.value {
    case 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
        return true
    case 0x2000...0x200A:
        return true
    default:
        return false
    }
}

/// `TextBox` is immutable, so the laid lines and the font are reused across tiles.
private final class LayoutStore: @unchecked Sendable {
    static let shared = LayoutStore()

    private struct Entry {
        weak var box: TextBox?
        var layout: TextLayout
    }

    private let lock = NSLock()
    private var entries: [ObjectIdentifier: Entry] = [:]

    func layout(for box: TextBox) -> TextLayout? {
        let key = ObjectIdentifier(box)
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key], entry.box === box else {
            if entries[key] != nil { entries[key] = nil }
            return nil
        }
        return entry.layout
    }

    func store(_ layout: TextLayout, for box: TextBox) {
        lock.lock()
        if entries.count > 64 {
            entries = entries.filter { $0.value.box != nil }
        }
        entries[ObjectIdentifier(box)] = Entry(box: box, layout: layout)
        lock.unlock()
    }
}
