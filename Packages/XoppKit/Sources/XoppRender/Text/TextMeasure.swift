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
                let spaceToken = token.unicodeScalars.allSatisfy { scalar in
                    scalar.value == 32 || scalar.value == 9 || scalar.value == 10 || scalar.value == 13
                        || scalar.value == 12 || scalar.value == 11
                }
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
        return TextLayout(lines: lines, width: max(1, maxW), lineH: metrics.lineH, ascent: metrics.ascent)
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
        let space = character.isWhitespace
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
