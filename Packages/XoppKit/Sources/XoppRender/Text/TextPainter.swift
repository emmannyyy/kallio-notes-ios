import CoreGraphics
import CoreText
import Foundation
import XoppCore

/// Draws a text or link box. The context is y-down, the same way the page painter sets it up.
/// Port of `drawText`. Glyphs are filled in the current transform.
enum TextPainter {
    static func draw(_ box: TextBox, in context: CGContext) {
        if box.text.isEmpty { return }
        let laid = TextMeasure.layout(box)
        let font = laid.font
        let boxW = box.wrap ?? laid.width
        let color = opaque(box.color)
        let cg = CGColor(
            red: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: 1
        )
        context.saveGState()
        let matrix = box.matrix
        context.concatenate(CGAffineTransform(
            a: matrix.xx, b: matrix.yx, c: matrix.xy, d: matrix.yy, tx: matrix.x, ty: matrix.y
        ))
        for (index, line) in laid.lines.enumerated() {
            var x = 0.0
            if box.wrap != nil, box.align == .center { x = (boxW - line.width) / 2 }
            else if box.wrap != nil, box.align == .right { x = boxW - line.width }
            let y = laid.ascent + Double(index) * laid.lineH
            if line.justify, line.words.count > 1 {
                let wordsWidth = line.words.reduce(0.0) { $0 + $1.width }
                let gap = (boxW - wordsWidth) / Double(line.words.count - 1)
                var cursor = 0.0
                for word in line.words {
                    draw(word.text, at: cursor, baseline: y, font: font, color: cg, in: context)
                    cursor += word.width + gap
                }
            } else {
                draw(line.text, at: x, baseline: y, font: font, color: cg, in: context)
            }
        }
        context.restoreGState()
    }

    /// Baseline `y` is in the current y-down space. The local flip turns the glyphs upright.
    private static func draw(
        _ text: String,
        at x: Double,
        baseline y: Double,
        font: CTFont,
        color: CGColor,
        in context: CGContext
    ) {
        if text.isEmpty { return }
        let attributes = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color,
        ] as CFDictionary
        guard let string = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attributes) else {
            return
        }
        let line = CTLineCreateWithAttributedString(string)
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        // macOS bitmap contexts smooth fonts; iPad does not. Match the iPad.
        context.setShouldSmoothFonts(false)
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        context.setAllowsFontSubpixelQuantization(false)
        context.setShouldSubpixelQuantizeFonts(false)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
