import CoreGraphics
import ImageIO
import XCTest
import XoppCore
@testable import XoppRender

final class StrokePainterTests: XCTestCase {
    func testTopLeftPixelIsTheFirstRow() throws {
        let bitmap = try bitmap(width: 4, height: 4)
        bitmap.context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        bitmap.context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixel = bitmap.pixel(x: 0, y: 0)
        XCTAssertEqual(pixel.r, 255)
        XCTAssertEqual(bitmap.pixel(x: 0, y: 3).r, 0)
    }

    func testTwoPointLineAtScaleTwoIsFourPixelsTall() throws {
        let scale = 2.0
        let bitmap = try bitmap(width: 80, height: 40)
        bitmap.fill(white)
        bitmap.setPageTransform(scaleX: scale, scaleY: scale)
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 4, y: 10, z: -1), StrokePoint(x: 30, y: 10, z: -1)]
        )
        StrokePainter.draw(stroke, in: bitmap.context)
        let covered = coveredRows(bitmap, x: 34, darkerThan: 128)
        XCTAssertEqual(covered, 4, "rows \(rowValues(bitmap, x: 34))")
    }

    func testYellowHighlighterOverMidGreyMultiplies() throws {
        let bitmap = try bitmap(width: 40, height: 40)
        bitmap.fill(Rgba(r: 128, g: 128, b: 128))
        bitmap.setPageTransform(scaleX: 1, scaleY: 1)
        let stroke = Stroke(
            tool: "highlighter",
            color: Rgba(r: 255, g: 255, b: 0),
            width: 20,
            points: [StrokePoint(x: 2, y: 20, z: -1), StrokePoint(x: 38, y: 20, z: -1)]
        )
        StrokePainter.draw(stroke, in: bitmap.context)
        let pixel = bitmap.pixel(x: 20, y: 20)
        XCTAssertLessThanOrEqual(abs(Int(pixel.r) - 128), 2)
        XCTAssertLessThanOrEqual(abs(Int(pixel.g) - 128), 2)
        XCTAssertLessThanOrEqual(abs(Int(pixel.b) - 68), 2)
    }

    func testFilledHighlighterUsesTheMask() throws {
        let bitmap = try bitmap(width: 40, height: 40)
        bitmap.fill(Rgba(r: 128, g: 128, b: 128))
        bitmap.setPageTransform(scaleX: 1, scaleY: 1)
        let stroke = Stroke(
            tool: "highlighter",
            color: Rgba(r: 255, g: 255, b: 0),
            width: 4,
            points: [
                StrokePoint(x: 8, y: 8, z: -1),
                StrokePoint(x: 32, y: 8, z: -1),
                StrokePoint(x: 32, y: 32, z: -1),
                StrokePoint(x: 8, y: 32, z: -1),
            ],
            fill: 255
        )
        StrokePainter.draw(stroke, in: bitmap.context)
        let pixel = bitmap.pixel(x: 20, y: 20)
        XCTAssertLessThanOrEqual(abs(Int(pixel.r) - 128), 2)
        XCTAssertLessThanOrEqual(abs(Int(pixel.g) - 128), 2)
        XCTAssertLessThanOrEqual(abs(Int(pixel.b) - 0), 2)
    }

    /// `cust: 0 0` used to spin forever inside the dashed contour. A zero or negative pattern is solid ink.
    func testZeroSumDashesDrawAsSolid() throws {
        let straight = [
            StrokePoint(x: 8, y: 16, z: -1),
            StrokePoint(x: 70, y: 16, z: -1),
        ]
        let pressured = [
            StrokePoint(x: 8, y: 16, z: 2),
            StrokePoint(x: 40, y: 22, z: 3.5),
            StrokePoint(x: 70, y: 14, z: -1),
        ]
        for points in [straight, pressured] {
            let solid = try paintDashes([], points: points)
            for dashes in [[0.0, 0.0], [0.0], [-2.0, 4.0], [Double.nan, 4.0]] {
                let painted = try paintDashes(dashes, points: points)
                let fraction = PixelCompare.mismatchFraction(
                    painted,
                    solid,
                    in: CGRect(x: 0, y: 0, width: solid.width, height: solid.height),
                    channelThreshold: 0
                )
                XCTAssertEqual(fraction, 0, "dashes \(dashes)")
            }
        }
        XCTAssertFalse(dashesPaint([0, 0]))
        XCTAssertFalse(dashesPaint([]))
        XCTAssertTrue(dashesPaint([6, 3]))
    }

    func testCapsAndDashCoverTheExpectedLengths() throws {
        let scale = 4.0
        let y = 8.0
        let bitmapWidth = 220
        let butt = try renderLine(cap: .butt, dashes: [], scale: scale, y: y, width: bitmapWidth)
        let square = try renderLine(cap: .square, dashes: [], scale: scale, y: y, width: bitmapWidth)
        let round = try renderLine(cap: .round, dashes: [], scale: scale, y: y, width: bitmapWidth)
        let dashed = try renderLine(cap: .butt, dashes: [6, 3], scale: scale, y: y, width: bitmapWidth, x1: 50)
        // 30 pt line at 4 px/pt. Butt adds nothing; square and round add half the 2 pt width at each end.
        XCTAssertEqual(Double(butt), 120, accuracy: 2)
        XCTAssertEqual(Double(square), 128, accuracy: 2)
        XCTAssertEqual(Double(round), 128, accuracy: 3)
        // 40 pt, pattern 6 on / 3 off, butt caps: 4 full periods and a 4 pt remainder of the next dash → 28 pt of ink.
        XCTAssertEqual(Double(dashed), 112, accuracy: 8)
    }

    func testIncrementalFrameMatchesAFullDraw() throws {
        try assertIncrementalMatchesFull(tool: .pen, color: black, width: 3, pressured: true)
        try assertIncrementalMatchesFull(tool: .highlighter, color: Rgba(r: 255, g: 255, b: 0), width: 8, pressured: false)
    }

    /// Xournal++ 1.2.7 at 72 dpi. Channel delta above 16 is 0 on this page; delta above 8 is about 0.28% (antialiasing).
    func testMatchesXournalppOnAPlainPage() throws {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "m1b-plain", withExtension: "png", subdirectory: "Reference")
        )
        let reference = try loadPNG(url)
        let ours = try bitmap(width: reference.width, height: reference.height)
        ours.fill(white)
        ours.setPageTransform(scaleX: 1, scaleY: 1)
        let strokes = [
            Stroke(tool: "pen", color: black, width: 2, points: [StrokePoint(x: 16, y: 28, z: -1), StrokePoint(x: 164, y: 28, z: -1)]),
            Stroke(tool: "pen", color: Rgba(r: 0xcc, g: 0, b: 0), width: 2.5, points: [StrokePoint(x: 18, y: 46, z: -1), StrokePoint(x: 150, y: 46, z: -1)], cap: .butt, dashes: [6, 3]),
            Stroke(
                tool: "pen",
                color: Rgba(r: 0x33, g: 0x33, b: 0xcc),
                width: 3,
                points: [
                    StrokePoint(x: 20, y: 62, z: 1.4),
                    StrokePoint(x: 55, y: 74, z: 3.6),
                    StrokePoint(x: 95, y: 58, z: 2.2),
                    StrokePoint(x: 145, y: 70, z: -1),
                ]
            ),
            Stroke(tool: "highlighter", color: Rgba(r: 255, g: 255, b: 0), width: 14, points: [StrokePoint(x: 16, y: 84, z: -1), StrokePoint(x: 160, y: 84, z: -1)]),
        ]
        for stroke in strokes { StrokePainter.draw(stroke, in: ours.context) }
        let whole = CGRect(x: 0, y: 0, width: reference.width, height: reference.height)
        let at8 = PixelCompare.mismatchFraction(ours, reference, in: whole, channelThreshold: 8)
        let at16 = PixelCompare.mismatchFraction(ours, reference, in: whole, channelThreshold: 16)
        assertClose(at8, 0.005, "Xournal++ delta > 8")
        XCTAssertEqual(at16, 0, "Xournal++ delta > 16")
    }

    func testAppendingAStrokeMatchesDrawingItLast() throws {
        let scale = 2.0
        let size = 80
        let first = lineStroke(color: black, width: 2, y: 16, x0: 8, x1: 36)
        let second = lineStroke(color: Rgba(r: 200, g: 0, b: 0), width: 3, y: 28, x0: 10, x1: 34)
        let third = Stroke(
            tool: "highlighter",
            color: Rgba(r: 255, g: 255, b: 0),
            width: 8,
            points: [StrokePoint(x: 6, y: 22, z: -1), StrokePoint(x: 38, y: 22, z: -1)]
        )
        let appended = try bitmap(width: size, height: size)
        appended.fill(white)
        appended.setPageTransform(scaleX: scale, scaleY: scale)
        StrokePainter.draw(first, in: appended.context)
        StrokePainter.draw(second, in: appended.context)
        StrokePainter.draw(third, in: appended.context)
        let full = try bitmap(width: size, height: size)
        full.fill(white)
        full.setPageTransform(scaleX: scale, scaleY: scale)
        StrokePainter.draw(first, in: full.context)
        StrokePainter.draw(second, in: full.context)
        StrokePainter.draw(third, in: full.context)
        let fraction = PixelCompare.mismatchFraction(
            appended,
            full,
            in: CGRect(x: 0, y: 0, width: size, height: size),
            channelThreshold: 0
        )
        assertClose(fraction, 0.001, "append vs full")
    }
}

private func loadPNG(_ url: URL) throws -> BitmapContext {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        XCTFail("png \(url.path)")
        return try bitmap(width: 1, height: 1)
    }
    let bitmap = try bitmap(width: image.width, height: image.height)
    bitmap.context.saveGState()
    bitmap.context.concatenate(bitmap.context.ctm.inverted())
    bitmap.context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    bitmap.context.restoreGState()
    return bitmap
}

private func bitmap(width: Int, height: Int) throws -> BitmapContext {
    try XCTUnwrap(BitmapContext(width: width, height: height))
}

private func coveredRows(_ bitmap: BitmapContext, x: Int, darkerThan: UInt8) -> Int {
    var count = 0
    for y in 0..<bitmap.height where bitmap.pixel(x: x, y: y).r < darkerThan {
        count += 1
    }
    return count
}

private func rowValues(_ bitmap: BitmapContext, x: Int) -> [UInt8] {
    (0..<bitmap.height).map { bitmap.pixel(x: x, y: $0).r }
}

private func renderLine(
    cap: CapStyle,
    dashes: [Double],
    scale: Double,
    y: Double,
    width: Int,
    x0: Double = 10,
    x1: Double = 40
) throws -> Int {
    let bitmap = try bitmap(width: width, height: 48)
    bitmap.fill(white)
    bitmap.setPageTransform(scaleX: scale, scaleY: scale)
    let stroke = Stroke(
        tool: "pen",
        color: black,
        width: 2,
        points: [StrokePoint(x: x0, y: y, z: -1), StrokePoint(x: x1, y: y, z: -1)],
        cap: cap,
        dashes: dashes
    )
    StrokePainter.draw(stroke, in: bitmap.context)
    let row = Int((y * scale).rounded())
    var count = 0
    for x in 0..<bitmap.width where bitmap.pixel(x: x, y: row).r < 128 {
        count += 1
    }
    return count
}

private func paintDashes(_ dashes: [Double], points: [StrokePoint]) throws -> BitmapContext {
    let bitmap = try bitmap(width: 160, height: 48)
    bitmap.fill(white)
    bitmap.setPageTransform(scaleX: 2, scaleY: 2)
    let stroke = Stroke(tool: "pen", color: black, width: 2, points: points, dashes: dashes)
    StrokePainter.draw(stroke, in: bitmap.context)
    return bitmap
}

private func lineStroke(color: Rgba, width: Double, y: Double, x0: Double, x1: Double) -> Stroke {
    Stroke(
        tool: "pen",
        color: color,
        width: width,
        points: [StrokePoint(x: x0, y: y, z: -1), StrokePoint(x: x1, y: y, z: -1)]
    )
}

private func assertIncrementalMatchesFull(
    tool: DrawingTool,
    color: Rgba,
    width: Double,
    pressured: Bool,
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    let scale = 2.0
    let pixelWidth = 280
    let pixelHeight = 120
    let pageWidth = Double(pixelWidth) / scale
    let pageHeight = Double(pixelHeight) / scale
    let draft = beginStroke(tool, color: color, width: width, sample: Sample(x: 12, y: 30, pressure: pressured ? 0.45 : nil))
    let planner = WetInkPlanner(
        canvasWidth: pixelWidth,
        canvasHeight: pixelHeight,
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        draft: draft
    )
    planner.reset()
    let highlighter = tool == .highlighter
    let incremental = try bitmap(width: pixelWidth, height: pixelHeight)
    if !highlighter { incremental.fill(white) }
    for index in 1...70 {
        let pressure = pressured ? 0.35 + 0.5 * (0.5 + 0.5 * sin(Double(index) / 5)) : nil
        let sample = Sample(
            x: 12 + Double(index) * 1.4,
            y: 30 + sin(Double(index) / 6) * 8,
            pressure: pressure
        )
        _ = extendStroke(draft, sample)
        let frame = planner.frame(predicted: [])
        WetInkRenderer.draw(
            frame,
            confirmed: draft.points,
            tool: tool,
            color: color,
            width: width,
            view: planner.view,
            into: incremental,
            regionFill: highlighter ? nil : white,
            opaqueOverlay: highlighter
        )
    }
    let painted: BitmapContext
    if highlighter {
        painted = try compositeMultiply(incremental, onto: white, alpha: StrokePainter.highlighterAlpha)
    } else {
        painted = incremental
    }
    let full = try bitmap(width: pixelWidth, height: pixelHeight)
    full.fill(white)
    full.setPageTransform(scaleX: scale, scaleY: scale)
    StrokePainter.draw(
        in: full.context,
        tool: tool.rawValue,
        color: color,
        width: width,
        points: draft.points,
        fill: -1,
        cap: .round,
        dashes: []
    )
    var minX = draft.points[0].x
    var minY = draft.points[0].y
    var maxX = minX
    var maxY = minY
    for point in draft.points {
        minX = min(minX, point.x)
        minY = min(minY, point.y)
        maxX = max(maxX, point.x)
        maxY = max(maxY, point.y)
    }
    let pad = width * 1.35 + 2
    let box = CGRect(
        x: (minX - pad) * scale,
        y: (minY - pad) * scale,
        width: (maxX - minX + pad * 2) * scale,
        height: (maxY - minY + pad * 2) * scale
    )
    let fraction = PixelCompare.mismatchFraction(painted, full, in: box, channelThreshold: 12)
    assertClose(fraction, 0.005, "\(tool.rawValue) incremental vs full", file: file, line: line)
}

/// The web's wet highlighter: opaque ink on the overlay, multiply and alpha once, when the overlay is shown.
private func compositeMultiply(_ overlay: BitmapContext, onto background: Rgba, alpha: Double) throws -> BitmapContext {
    let bitmap = try bitmap(width: overlay.width, height: overlay.height)
    bitmap.fill(background)
    guard let image = overlay.makeImage() else {
        XCTFail("overlay image")
        return bitmap
    }
    bitmap.context.saveGState()
    bitmap.context.concatenate(bitmap.context.ctm.inverted())
    bitmap.context.setBlendMode(.multiply)
    bitmap.context.setAlpha(CGFloat(alpha))
    bitmap.context.draw(image, in: CGRect(x: 0, y: 0, width: overlay.width, height: overlay.height))
    bitmap.context.restoreGState()
    return bitmap
}
