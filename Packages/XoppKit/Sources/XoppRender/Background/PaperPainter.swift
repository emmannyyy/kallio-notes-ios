// SPDX-License-Identifier: GPL-2.0-or-later
// Parts of this file were translated from Xournal++ (https://github.com/xournalpp/xournalpp)
// C++ to Swift and changed for Kallio Notes in 2026. Upstream source:
//   src/core/view/background/{BaseIsometric,Dotted,Graph,IsoDotted,IsoGraph,Lined,OneColor,Ruled,Staves}BackgroundView.cpp
// Copyright (C) the Xournal++ authors. See NOTICE.md.

import CoreGraphics
import Foundation
import XoppCore

/// Solid paper styles. Port of `render/background.ts`. The context is y-down.
enum PaperPainter {
    static func draw(
        width: Double,
        height: Double,
        color: Rgba,
        style: String,
        config: String,
        in context: CGContext
    ) {
        let cfg = configMap(config)
        fill(color, width: width, height: height, in: context)
        switch style {
        case "ruled":
            _ = drawRuledLines(width: width, height: height, paper: color, cfg: cfg, in: context)
        case "lined":
            let lineWidth = drawRuledLines(width: width, height: height, paper: color, cfg: cfg, in: context)
            var margin = num(cfg, "m1", 72)
            if margin < 0 { margin += width }
            let marginColor = isLight(color) ? colorOr(cfg, "f2", deepPink) : colorOr(cfg, "af2", midnightBlue)
            context.beginPath()
            context.move(to: CGPoint(x: margin, y: 0))
            context.addLine(to: CGPoint(x: margin, y: height))
            setStroke(marginColor, in: context)
            context.setLineWidth(lineWidth)
            context.setLineCap(.butt)
            context.strokePath()
        case "graph":
            drawGraph(width: width, height: height, paper: color, cfg: cfg, in: context)
        case "dotted":
            drawDotted(width: width, height: height, paper: color, cfg: cfg, in: context)
        case "staves":
            drawStaves(width: width, height: height, paper: color, cfg: cfg, in: context)
        case "isograph":
            drawIso(width: width, height: height, paper: color, cfg: cfg, kind: .graph, in: context)
        case "isodotted":
            drawIso(width: width, height: height, paper: color, cfg: cfg, kind: .dots, in: context)
        default:
            break
        }
    }

    private enum IsoKind { case graph, dots }

    private static func configMap(_ config: String) -> [String: String] {
        var data: [String: String] = [:]
        if config.isEmpty { return data }
        for part in config.split(separator: ",", omittingEmptySubsequences: false) {
            let piece = String(part)
            guard let eq = piece.lastIndex(of: "="), eq > piece.startIndex else { continue }
            data[String(piece[..<eq])] = String(piece[piece.index(after: eq)...])
        }
        return data
    }

    /// JS `Number` trims and treats `""` as 0. Anything else non-finite uses the fallback.
    private static func num(_ cfg: [String: String], _ key: String, _ fallback: Double) -> Double {
        guard let raw = cfg[key] else { return fallback }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }
        guard let value = Double(trimmed), value.isFinite else { return fallback }
        return value
    }

    /// A non-finite or enormous stroke width is the style's normal width.
    private static func strokeWidth(_ value: Double, fallback: Double) -> Double {
        guard value.isFinite, value > 0, value <= 256 else { return fallback }
        return value
    }

    /// `Int(_:)` traps on NaN, infinity and values outside the integer range.
    private static func safeInt(_ value: Double) -> Int? {
        guard value.isFinite, abs(value) < 1e9 else { return nil }
        return Int(value.rounded(.towardZero))
    }

    /// Spacing below a quarter point, or more than 20 000 lines, is not paper.
    /// The caller has already filled the page colour, so this is plain paper.
    private static let minimumStep = 0.25
    private static let maximumSpan = 20_000

    private static func colorOr(_ cfg: [String: String], _ key: String, _ fallback: Rgba) -> Rgba {
        guard let raw = cfg[key], !raw.isEmpty else { return fallback }
        let hex = raw.hasPrefix("#") ? raw : "#\(raw)"
        return parseColor(hex, fallback: fallback)
    }

    private static func indexBounds(
        min: Double,
        max: Double,
        step: Double,
        margin: Double,
        length: Double
    ) -> (Int, Int) {
        if !(step.isFinite && step >= minimumStep) { return (0, -1) }
        guard let start = safeInt(ceil(Swift.max(min, margin) / step)),
              let end = safeInt(floor(Swift.min(max, length - margin) / step)) else {
            return (0, -1)
        }
        if end - start > maximumSpan { return (0, -1) }
        return (start, end)
    }

    @discardableResult
    private static func drawRuledLines(
        width: Double,
        height: Double,
        paper: Rgba,
        cfg: [String: String],
        in context: CGContext
    ) -> Double {
        let lineWidth = strokeWidth(num(cfg, "lw", 0.5), fallback: 0.5)
        let spacing = num(cfg, "r1", 24)
        let lineColor = isLight(paper) ? colorOr(cfg, "f1", dodgerBlue) : colorOr(cfg, "af1", darkSlate)
        let header = 80.0
        let footer = 60.0
        let bounds = indexBounds(
            min: 0 - header - 0.5 * lineWidth,
            max: height - header + 0.5 * lineWidth,
            step: spacing,
            margin: 0,
            length: height - header - footer
        )
        context.beginPath()
        if bounds.1 >= bounds.0 {
            for index in bounds.0...bounds.1 {
                let y = header + Double(index) * spacing
                context.move(to: CGPoint(x: 0, y: y))
                context.addLine(to: CGPoint(x: width, y: y))
            }
        }
        setStroke(lineColor, in: context)
        context.setLineWidth(lineWidth)
        context.setLineCap(.butt)
        context.strokePath()
        return lineWidth
    }

    private static func drawGraph(
        width: Double,
        height: Double,
        paper: Rgba,
        cfg: [String: String],
        in context: CGContext
    ) {
        let lineWidth = strokeWidth(num(cfg, "lw", 0.5), fallback: 0.5)
        let square = num(cfg, "r1", 14.17)
        let margin = num(cfg, "m1", 0)
        let boldRaw = num(cfg, "bli", 0).rounded(.towardZero)
        let boldEvery = max(0, Int(exactly: boldRaw) ?? 0)
        let boldWidth = strokeWidth(num(cfg, "blw", 1.5), fallback: 1.5)
        let foreground = isLight(paper) ? colorOr(cfg, "f1", silver) : colorOr(cfg, "af1", darkSlate)
        var roundUp = false
        if margin > 0, num(cfg, "rm", 0) != 0 { roundUp = true }

        var minX = 0.0
        var maxX = width
        var minY = 0.0
        var maxY = height
        if margin > 0 {
            minX = max(minX, margin)
            maxX = min(maxX, width - margin)
            minY = max(minY, margin)
            maxY = min(maxY, height - margin)
        }
        let half = 0.5 * (boldEvery > 0 ? boldWidth : lineWidth)
        let clearance = max(margin, half)
        let xBounds = indexBounds(min: minX - half, max: maxX + half, step: square, margin: clearance, length: width)
        let yBounds = indexBounds(min: minY - half, max: maxY + half, step: square, margin: clearance, length: height)
        if roundUp {
            let px = indexBounds(min: margin - half, max: width - margin + half, step: square, margin: clearance, length: width)
            let py = indexBounds(min: margin - half, max: height - margin + half, step: square, margin: clearance, length: height)
            minX = max(minX, square * Double(px.0))
            maxX = min(maxX, square * Double(px.1))
            minY = max(minY, square * Double(py.0))
            maxY = min(maxY, square * Double(py.1))
        }

        context.saveGState()
        setStroke(foreground, in: context)
        context.setLineCap(.square)
        func strokeRange(_ strokeWidth: Double, bold: Bool) {
            context.setLineWidth(strokeWidth)
            context.beginPath()
            if minY < maxY, xBounds.1 >= xBounds.0 {
                for index in xBounds.0...xBounds.1 {
                    let onBold = boldEvery > 0 && index % boldEvery == 0
                    if boldEvery > 0, onBold != bold { continue }
                    let x = Double(index) * square
                    context.move(to: CGPoint(x: x, y: minY))
                    context.addLine(to: CGPoint(x: x, y: maxY))
                }
            }
            if minX < maxX, yBounds.1 >= yBounds.0 {
                for index in yBounds.0...yBounds.1 {
                    let onBold = boldEvery > 0 && index % boldEvery == 0
                    if boldEvery > 0, onBold != bold { continue }
                    let y = Double(index) * square
                    context.move(to: CGPoint(x: minX, y: y))
                    context.addLine(to: CGPoint(x: maxX, y: y))
                }
            }
            context.strokePath()
        }
        if boldEvery > 0 {
            strokeRange(lineWidth, bold: false)
            strokeRange(boldWidth, bold: true)
        } else {
            strokeRange(lineWidth, bold: false)
        }
        context.restoreGState()
    }

    private static func drawDotted(
        width: Double,
        height: Double,
        paper: Rgba,
        cfg: [String: String],
        in context: CGContext
    ) {
        let lineWidth = strokeWidth(num(cfg, "lw", 1.5), fallback: 1.5)
        let square = num(cfg, "r1", 14.17)
        let foreground = isLight(paper) ? colorOr(cfg, "f1", silver) : colorOr(cfg, "af1", darkSlate)
        let half = 0.5 * lineWidth
        let xBounds = indexBounds(min: 0 - half, max: width + half, step: square, margin: half, length: width)
        let yBounds = indexBounds(min: 0 - half, max: height + half, step: square, margin: half, length: height)
        let radius = lineWidth / 2
        guard xBounds.1 >= xBounds.0, yBounds.1 >= yBounds.0 else { return }
        context.saveGState()
        setFill(foreground, in: context)
        context.beginPath()
        for i in xBounds.0...xBounds.1 {
            let x = Double(i) * square
            for j in yBounds.0...yBounds.1 {
                let y = Double(j) * square
                context.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
        context.fillPath()
        context.restoreGState()
    }

    private static func drawStaves(
        width: Double,
        height: Double,
        paper: Rgba,
        cfg: [String: String],
        in context: CGContext
    ) {
        let lineWidth = strokeWidth(num(cfg, "lw", 0.5), fallback: 0.5)
        let foreground = isLight(paper) ? colorOr(cfg, "f1", black) : colorOr(cfg, "af1", white)
        let header = 80.0
        let footer = 60.0
        let margin = 50.0
        let linesSpacing = 5.0
        let stavesSpacing = 40.0
        let staffHeight = lineWidth + 4 * linesSpacing
        let offsetStep = stavesSpacing + staffHeight + 4 * lineWidth
        let bounds = indexBounds(
            min: 0 - header - staffHeight,
            max: height + 0.5 * lineWidth - header,
            step: offsetStep,
            margin: 0,
            length: height - header - footer
        )
        context.saveGState()
        context.beginPath()
        if bounds.1 >= bounds.0 {
            for index in bounds.0...bounds.1 {
                let offset = header + Double(index) * offsetStep
                for line in 0..<5 {
                    let y = offset + Double(line) * linesSpacing
                    context.move(to: CGPoint(x: margin, y: y))
                    context.addLine(to: CGPoint(x: width - margin, y: y))
                }
                context.addLine(to: CGPoint(x: width - margin, y: offset))
                context.move(to: CGPoint(x: margin, y: offset))
                context.addLine(to: CGPoint(x: margin, y: offset + 4 * linesSpacing))
            }
        }
        setStroke(foreground, in: context)
        context.setLineWidth(lineWidth)
        context.setLineCap(.square)
        context.strokePath()
        context.restoreGState()
    }

    private static func drawIso(
        width: Double,
        height: Double,
        paper: Rgba,
        cfg: [String: String],
        kind: IsoKind,
        in context: CGContext
    ) {
        let lineWidth = strokeWidth(num(cfg, "lw", kind == .graph ? 1 : 1.5), fallback: kind == .graph ? 1 : 1.5)
        let triangle = num(cfg, "r1", 14.17)
        let foreground = isLight(paper) ? colorOr(cfg, "f1", silver) : colorOr(cfg, "af1", darkSlate)
        guard triangle.isFinite, triangle >= minimumStep else { return }
        let xstep = (3.0.squareRoot() / 2) * triangle
        let ystep = triangle / 2
        guard xstep >= minimumStep, ystep >= minimumStep else { return }
        let margin = triangle
        guard let contentCols = safeInt(floor((width - 2 * margin) / xstep)),
              let contentRows = safeInt(floor((height - 2 * margin) / ystep)) else { return }
        let contentW = Double(contentCols) * xstep
        let contentH = Double(contentRows) * ystep
        var originX = (width - contentW) / 2
        var originY = (height - contentH) / 2
        let half = 0.5 * lineWidth
        let xBounds = indexBounds(
            min: 0 - half - xstep - originX,
            max: width + half + xstep - originX,
            step: xstep,
            margin: 0,
            length: contentW
        )
        let yBounds = indexBounds(
            min: 0 - half - ystep - originY,
            max: height + half + ystep - originY,
            step: ystep,
            margin: 0,
            length: contentH
        )
        var ix0 = xBounds.0
        let ix1 = xBounds.1
        var iy0 = yBounds.0
        let iy1 = yBounds.1
        if (iy0 + ix0) % 2 != 0 {
            if ix0 != 0 { ix0 -= 1 } else { iy0 -= 1 }
        }
        originX += Double(ix0) * xstep
        originY += Double(iy0) * ystep
        let cols = ix1 - ix0
        let rows = iy1 - iy0

        context.saveGState()
        setStroke(foreground, in: context)
        setFill(foreground, in: context)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        let gridW = Double(cols) * xstep
        let gridH = Double(rows) * ystep
        if kind == .dots {
            let radius = lineWidth / 2
            context.beginPath()
            if cols >= 0 {
                for col in 0...cols {
                    let x = Double(col) * xstep
                    let even = col % 2 == 0
                    let yoff = even ? ystep : 0
                    let rowsInCol = even ? rows - 2 : rows
                    if rowsInCol >= 0 {
                        var row = 0
                        while row <= rowsInCol {
                            let y = yoff + Double(row) * ystep
                            let px = originX + x
                            let py = originY + y
                            context.addEllipse(in: CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2))
                            row += 2
                        }
                    }
                }
            }
            context.fillPath()
        } else {
            context.beginPath()
            func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
                context.move(to: CGPoint(x: originX + x1, y: originY + y1))
                context.addLine(to: CGPoint(x: originX + x2, y: originY + y2))
            }
            line(0, 0, gridW, 0)
            line(0, gridH, gridW, gridH)
            if cols >= 0 {
                for col in 0...cols { line(Double(col) * xstep, 0, Double(col) * xstep, gridH) }
            }
            let hdiags = Int(floor(Double(cols) / 2))
            let vdiags = Int(floor(Double(rows) / 2))
            let diags = hdiags + vdiags
            let hcorr = cols - 2 * hdiags
            let vcorr = rows - 2 * vdiags
            let diagonalCount = diags + hcorr * vcorr
            if diagonalCount > 0 {
                for d in 0..<diagonalCount {
                    var x1 = gridW
                    var y1 = 0.0
                    if d < hdiags { x1 = xstep + Double(d) * 2 * xstep }
                    else { y1 = ystep + Double(d - hdiags) * 2 * ystep - Double(hcorr) * ystep }
                    var x2 = 0.0
                    var y2 = gridH
                    if d < vdiags { y2 = ystep + Double(d) * 2 * ystep }
                    else { x2 = xstep + Double(d - vdiags) * 2 * xstep - Double(vcorr) * xstep }
                    line(x1, y1, x2, y2)
                }
            }
            if diags > 0 {
                for d in 0..<diags {
                    var x1 = 0.0
                    var y1 = 0.0
                    if d < hdiags { x1 = gridW - (xstep + Double(d) * 2 * xstep) - Double(hcorr) * xstep }
                    else { y1 = ystep + Double(d - hdiags) * 2 * ystep }
                    var x2 = gridW
                    var y2 = gridH
                    if d < vdiags { y2 = ystep + Double(d) * 2 * ystep + Double(hcorr) * ystep }
                    else { x2 = gridW - (xstep + Double(d - vdiags) * 2 * xstep) + Double(vcorr - hcorr) * xstep }
                    line(x1, y1, x2, y2)
                }
            }
            context.strokePath()
        }
        context.restoreGState()
    }

    private static func fill(_ color: Rgba, width: Double, height: Double, in context: CGContext) {
        setFill(Rgba(r: color.r, g: color.g, b: color.b, a: 255), in: context)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    private static func setFill(_ color: Rgba, in context: CGContext) {
        context.setFillColor(
            red: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: CGFloat(color.a) / 255
        )
    }

    private static func setStroke(_ color: Rgba, in context: CGContext) {
        context.setStrokeColor(
            red: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: 1
        )
    }
}
