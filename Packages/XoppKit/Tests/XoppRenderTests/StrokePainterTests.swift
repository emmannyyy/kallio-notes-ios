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

    func testDashedIncrementalWetInkMatchesFullDrawForAllStyles() throws {
        let styles: [LineStyle] = [.dot, .dash, .dashdot]
        for style in styles {
            try assertIncrementalMatchesFull(tool: .pen, color: black, width: 2.2, pressured: false, dashes: style.namedDashes)
            try assertIncrementalMatchesFull(tool: .pen, color: Rgba(r: 0x33, g: 0x33, b: 0xcc), width: 2.5, pressured: true, dashes: style.namedDashes)
            try assertIncrementalMatchesFull(tool: .highlighter, color: Rgba(r: 255, g: 255, b: 0), width: 6, pressured: false, dashes: style.namedDashes)
        }
    }

    func testStrokeStylesRenderDistinctGapPatternsAndExportToPdf() throws {
        let scale = 4.0
        let y = 10.0
        let width = 360
        let solid = try renderLine(cap: .round, dashes: LineStyle.solid.namedDashes, scale: scale, y: y, width: width, x0: 10, x1: 80)
        let dashed = try renderLine(cap: .round, dashes: LineStyle.dash.namedDashes, scale: scale, y: y, width: width, x0: 10, x1: 80)
        let dashdot = try renderLine(cap: .round, dashes: LineStyle.dashdot.namedDashes, scale: scale, y: y, width: width, x0: 10, x1: 80)
        let dotted = try renderLine(cap: .round, dashes: LineStyle.dot.namedDashes, scale: scale, y: y, width: width, x0: 10, x1: 80)
        // Each style has progressively fewer inked pixels along the 70 pt line.
        XCTAssertGreaterThan(solid, dashed)
        XCTAssertGreaterThan(dashed, dashdot)
        XCTAssertGreaterThan(dashdot, dotted)
        XCTAssertGreaterThan(dotted, 40)

        // Exported PDF draws through StrokePainter and preserves the dashed pattern.
        let doc = blankLinedDocument()
        for (index, style) in LineStyle.allCases.enumerated() {
            let sy = 80.0 + Double(index) * 30.0
            let stroke = Stroke(
                tool: "pen",
                color: black,
                width: 2.0,
                points: [StrokePoint(x: 40, y: sy, z: -1), StrokePoint(x: 240, y: sy, z: -1)],
                cap: .round,
                dashes: style.namedDashes
            )
            _ = try insertStroke(doc, pageIndex: 0, stroke: stroke)
        }
        let pdfData = PdfExporter.makePDF(document: doc, pdf: nil, cache: ImageCache(), assets: PdfAssetBag())
        XCTAssertFalse(pdfData.isEmpty)
        let provider = try XCTUnwrap(CGDataProvider(data: pdfData as CFData))
        let pdfDoc = try XCTUnwrap(CGPDFDocument(provider))
        let pdfPage = try XCTUnwrap(pdfDoc.page(at: 1))
        let rendered = try bitmap(width: 300, height: 220)
        rendered.fill(white)
        rendered.context.saveGState()
        rendered.context.translateBy(x: 0, y: CGFloat(doc.pages[0].height))
        rendered.context.scaleBy(x: 1, y: -1)
        rendered.context.drawPDFPage(pdfPage)
        rendered.context.restoreGState()
        func rowInk(_ yPt: Int) -> Int {
            (40..<240).reduce(0) { total, x in
                total + (rendered.pixel(x: x, y: yPt).r < 128 ? 1 : 0)
            }
        }
        let pdfSolid = rowInk(80)
        let pdfDot = rowInk(110)
        let pdfDash = rowInk(140)
        let pdfDashDot = rowInk(170)
        XCTAssertGreaterThan(pdfSolid, pdfDash)
        XCTAssertGreaterThan(pdfDash, pdfDashDot)
        XCTAssertGreaterThan(pdfDashDot, pdfDot)
        XCTAssertGreaterThan(pdfDot, 20)
    }

    /// Thick pens keep visible gaps: `dashesFor` scales the pattern, so a dotted 5 pt line is
    /// still separate dots (with the unscaled [0.5, 3] the round caps would merge into one line).
    func testThickDottedLineStaysSeparateDots() throws {
        func runs(_ dashes: [Double], width: Double) throws -> Int {
            let bitmap = try bitmap(width: 400, height: 40)
            bitmap.fill(white)
            bitmap.setPageTransform(scaleX: 2, scaleY: 2)
            let stroke = Stroke(
                tool: "pen",
                color: black,
                width: width,
                points: [StrokePoint(x: 10, y: 10, z: -1), StrokePoint(x: 190, y: 10, z: -1)],
                dashes: dashes
            )
            StrokePainter.draw(stroke, in: bitmap.context)
            var count = 0
            var was = false
            for x in 0..<bitmap.width {
                let inked = bitmap.pixel(x: x, y: 20).r < 128
                if inked && !was { count += 1 }
                was = inked
            }
            return count
        }
        XCTAssertEqual(try runs([], width: 5), 1)
        XCTAssertEqual(try runs(LineStyle.dot.namedDashes, width: 5), 1, "unscaled dots merge at 5 pt")
        XCTAssertGreaterThan(try runs(dashesFor(.dot, width: 5), width: 5), 10)
        XCTAssertGreaterThan(try runs(dashesFor(.dash, width: 5), width: 5), 4)
    }

    /// A fountain stroke that lifts (zero pressure) part-way keeps one dash pattern along its
    /// whole length: the second portion starts where the first left off, not at phase 0.
    func testDashedPressureGapCarriesThePatternOn() throws {
        var points: [StrokePoint] = []
        for index in 0...30 { points.append(StrokePoint(x: 10 + Double(index) * 5, y: 12, z: index == 15 ? 0 : 2)) }
        let dashes = LineStyle.dash.namedDashes
        let whole = try bitmap(width: 360, height: 48)
        whole.fill(white)
        whole.setPageTransform(scaleX: 2, scaleY: 2)
        StrokePainter.draw(Stroke(tool: "pen", color: black, width: 2, points: points, dashes: dashes), in: whole.context)

        // The second portion alone, with the arc length before it as its phase.
        let second = try bitmap(width: 360, height: 48)
        second.fill(white)
        second.setPageTransform(scaleX: 2, scaleY: 2)
        StrokePainter.draw(
            in: second.context,
            tool: "pen",
            color: black,
            width: 2,
            points: points,
            range: 16..<points.count,
            dashes: dashes,
            dashPhase: 16 * 5
        )
        // Same pixels right of the gap (x from 95 pt on).
        var differ = 0
        for x in 190..<340 where (whole.pixel(x: x, y: 24).r < 128) != (second.pixel(x: x, y: 24).r < 128) {
            differ += 1
        }
        XCTAssertLessThanOrEqual(differ, 2)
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

    /// Line styles (issue #13): a file XoppCore writes, opened and drawn by desktop Xournal++ 1.2.7
    /// at 72 dpi (`Reference/line-styles.png`, from `scripts/xournalpp-check.sh`), against our painter.
    /// Named (`dot`, `dash`, `dashdot`) and width-scaled (`cust: …`) patterns, ball, fountain and highlighter.
    /// Regenerate: `XOPP_STYLE_DUMP=1 scripts/test.sh --filter LineStylesMatchXournalpp`, then
    /// `scripts/xournalpp-check.sh .diff/line-styles.xopp` and copy `.diff/line-styles.png` to Reference.
    func testLineStylesMatchXournalpp() throws {
        let page = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="xournal-ios" fileversion="4">
        <title>Line styles</title>
        <page width="200" height="170"><background type="solid" color="#ffffffff" style="plain"/><layer/></page>
        </xournal>
        """
        let doc = try read(data: Data(page.utf8))
        func line(_ style: LineStyle, _ width: Double, y: Double, tool: String = "pen", color: Rgba = black) -> Stroke {
            Stroke(
                tool: tool,
                color: color,
                width: width,
                points: [StrokePoint(x: 14, y: y, z: -1), StrokePoint(x: 186, y: y, z: -1)],
                dashes: dashesFor(style, width: width)
            )
        }
        var fountain: [StrokePoint] = []
        for index in 0...16 {
            fountain.append(StrokePoint(x: 14 + Double(index) * 10.75, y: 142 + 6 * sin(Double(index) / 2.5), z: 1.2 + Double(index % 5) * 0.35))
        }
        let strokes = [
            line(.solid, 0.85, y: 14),
            line(.dot, 0.85, y: 28),
            line(.dash, 1.41, y: 42),
            line(.dashdot, 0.85, y: 56),
            line(.dot, 2.26, y: 72, color: Rgba(r: 0xcc, g: 0, b: 0)),
            line(.dashdot, 2.26, y: 88, color: Rgba(r: 0x33, g: 0x33, b: 0xcc)),
            line(.dash, 8.5, y: 110, tool: "highlighter", color: Rgba(r: 255, g: 255, b: 0)),
            Stroke(tool: "pen", color: Rgba(r: 0, g: 0x80, b: 0), width: 2, points: fountain, dashes: dashesFor(.dot, width: 1.41)),
        ]
        for stroke in strokes { _ = try insertStroke(doc, pageIndex: 0, stroke: stroke) }
        let data = try write(doc)
        if ProcessInfo.processInfo.environment["XOPP_STYLE_DUMP"] == "1" {
            let root = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            let dir = root.appendingPathComponent(".diff")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent("line-styles.xopp"))
        }

        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "line-styles", withExtension: "png", subdirectory: "Reference")
        )
        let reference = try loadPNG(url)
        let ours = try bitmap(width: reference.width, height: reference.height)
        ours.fill(white)
        ours.setPageTransform(scaleX: 1, scaleY: 1)
        for element in try read(data: data).pages[0].layers[0].elements {
            if let stroke = element.stroke { StrokePainter.draw(stroke, in: ours.context) }
        }
        if ProcessInfo.processInfo.environment["XOPP_STYLE_DUMP"] == "1", let image = ours.context.makeImage() {
            let root = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            let url = root.appendingPathComponent(".diff/line-styles-ios.png")
            if let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, image, nil)
                CGImageDestinationFinalize(dest)
            }
        }
        // One band per stroke, so a failure names the style that drifted. Each style must have the
        // same number of dots or dashes as Xournal++, and each of our inked columns must be within
        // 1 px of Xournal++ ink. Pixels are compared too, except on the 0.85 pt dotted and dash-dot
        // lines: there cairo spreads a sub-pixel dot over two columns and CoreGraphics puts lighter
        // ink in one (same positions, same count; at 2x and up on the iPad they look the same).
        let bands: [(name: String, rows: ClosedRange<Int>, pixels: Bool)] = [
            ("solid", 8...20, true), ("dot", 22...34, false), ("dash", 36...48, true), ("dashdot", 50...62, false),
            ("dot thick", 64...80, true), ("dashdot thick", 81...95, true), ("dash highlighter", 100...120, true),
            ("dot fountain", 126...160, true),
        ]
        func inkColumns(_ image: BitmapContext, _ rows: ClosedRange<Int>) -> [Bool] {
            (0..<image.width).map { x in rows.contains { y in image.pixel(x: x, y: y).r < 250 || image.pixel(x: x, y: y).b < 250 } }
        }
        func runs(_ columns: [Bool]) -> Int {
            columns.indices.filter { columns[$0] && ($0 == 0 || !columns[$0 - 1]) }.count
        }
        for band in bands {
            let theirs = inkColumns(reference, band.rows)
            let mine = inkColumns(ours, band.rows)
            XCTAssertEqual(runs(mine), runs(theirs), "\(band.name): dots or dashes")
            let stray = mine.indices.filter { x in
                mine[x] && !(max(0, x - 1)...min(theirs.count - 1, x + 1)).contains { theirs[$0] }
            }
            XCTAssertEqual(stray, [], "\(band.name): ink where Xournal++ has none")
            if band.pixels {
                let box = CGRect(x: 0, y: band.rows.lowerBound, width: reference.width, height: band.rows.count)
                let at16 = PixelCompare.mismatchFraction(ours, reference, in: box, channelThreshold: 16)
                assertClose(at16, 0.005, "Xournal++ \(band.name) delta > 16")
            }
        }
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
    dashes: [Double] = [],
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    let scale = 2.0
    let pixelWidth = 280
    let pixelHeight = 120
    let pageWidth = Double(pixelWidth) / scale
    let pageHeight = Double(pixelHeight) / scale
    let draft = beginStroke(
        tool,
        color: color,
        width: width,
        sample: Sample(x: 12, y: 30, pressure: pressured ? 0.45 : nil),
        options: BeginOptions(pressure: pressured, dashes: dashes)
    )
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
            dashes: dashes,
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
        dashes: dashes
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
    assertClose(fraction, 0.005, "\(tool.rawValue) dashes \(dashes) incremental vs full", file: file, line: line)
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
