import CoreGraphics
import Foundation
import PDFKit
import XCTest
import XoppCore
@testable import XoppRender

/// Whiteboard export, cover, saved size with real text metrics, and performance
/// (xournal-ios#14, web #30). See docs/WHITEBOARD.md.
final class WhiteboardRenderTests: XCTestCase {
    private let blue = Rgba(r: 51, g: 51, b: 204)

    private func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, width: Double = 3) -> Stroke {
        let points = (0...10).map { i in
            StrokePoint(x: x0 + (x1 - x0) * Double(i) / 10, y: y0 + (y1 - y0) * Double(i) / 10, z: -1)
        }
        return Stroke(tool: "pen", color: blue, width: width, points: points)
    }

    /// A board that the view grew to 20,000 × 15,000 with ink near the start and far out.
    private func farBoard() throws -> XoppDocument {
        let doc = whiteboardDocument()
        doc.pages[0].growOpenSize(width: 20_000, height: 15_000)
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(100, 100, 400, 300))
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(5000, 4000, 5600, 4400))
        return doc
    }

    func testSavedSizeCountsTextWithRealMetrics() throws {
        let doc = whiteboardDocument()
        _ = try insertElements(
            doc,
            pageIndex: 0,
            elements: [createText(x: 3000, y: 2500, text: "A mind map node", font: "Sans", size: 24, color: blue)]
        )
        let b = try XCTUnwrap(Whiteboard.contentBounds(doc.pages[0], measure: measureTextBox))
        XCTAssertGreaterThan(b.maxX, 3000 + 24 * 3)
        XCTAssertGreaterThan(b.maxY, 2500 + 24)
        let size = Whiteboard.savedSize(doc.pages[0], measure: measureTextBox)
        XCTAssertEqual(size.width, ceil(b.maxX + Whiteboard.pad))
    }

    func testPdfExportIsOnePageAtTheSavedSize() throws {
        let doc = try farBoard()
        let saved = Whiteboard.savedSize(doc.pages[0], measure: measureTextBox)
        let data = PdfExporter.makePDF(document: doc, pdf: nil, cache: ImageCache(), assets: PdfAssetBag())
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(pdf.pageCount, 1)
        let box = try XCTUnwrap(pdf.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(box.width, saved.width, accuracy: 0.5)
        XCTAssertEqual(box.height, saved.height, accuracy: 0.5)
        // Content right/bottom + 120 pt, from the fixed top-left corner: not the grown 20,000 pt.
        XCTAssertLessThan(box.width, 5800)
        XCTAssertGreaterThanOrEqual(box.width, 5600 + Whiteboard.pad)
        // The open page is untouched.
        XCTAssertEqual(doc.pages[0].width, 20_000)
        // Both strokes are in the PDF: near the start and far out (page points × 0.1).
        let image = try XCTUnwrap(rasterize(try XCTUnwrap(pdf.page(at: 0)), scale: 0.1))
        XCTAssertGreaterThan(inkPixels(image, around: CGPoint(x: 25, y: 20), radius: 3), 0, "stroke near the start")
        XCTAssertGreaterThan(inkPixels(image, around: CGPoint(x: 530, y: 420), radius: 4), 0, "stroke far out")
    }

    func testEmptyBoardExportsTheStartSize() throws {
        let doc = whiteboardDocument()
        doc.pages[0].growOpenSize(width: 9000, height: 7000)
        let data = PdfExporter.makePDF(document: doc, pdf: nil, cache: ImageCache(), assets: PdfAssetBag())
        let box = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(box.width, Whiteboard.startWidth, accuracy: 0.5)
        XCTAssertEqual(box.height, Whiteboard.startHeight, accuracy: 0.5)
    }

    func testCoverShowsTheContentNotTheGrownPage() throws {
        let doc = try farBoard()
        let page = try XCTUnwrap(Whiteboard.pagesForExport(doc, measure: measureTextBox).first)
        let png = try XCTUnwrap(Thumbnailer.png(
            snapshot: PageSnapshot(page: page),
            width: 240,
            cache: ImageCache(),
            assets: PdfAssetBag()
        ))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 240)
        // Aspect of the saved page (about 5720 × 4520), not of the grown 20,000 × 15,000.
        XCTAssertEqual(Double(image.height), 240 * page.height / page.width, accuracy: 1)
        // Image space is y-down. 240 / 5720 ≈ 0.042 px per pt: far stroke near (225, 176).
        let k = 240 / page.width
        XCTAssertGreaterThan(inkPixels(image, around: CGPoint(x: 5300 * k, y: 4200 * k), radius: 4), 0)
        XCTAssertGreaterThan(inkPixels(image, around: CGPoint(x: 250 * k, y: 200 * k), radius: 3), 0)
    }

    func testXournalExportWritesTheSavedSize() throws {
        let doc = try farBoard()
        let exported = try XournalExport.buildXournalFile(document: doc, title: "Whiteboard", assets: PdfAssetBag())
        XCTAssertEqual(exported.name, "Whiteboard.xopp")
        let back = try read(data: exported.data)
        XCTAssertTrue(back.isWhiteboard)
        let saved = Whiteboard.savedSize(doc.pages[0], measure: measureTextBox)
        XCTAssertEqual(back.pages[0].width, saved.width)
        XCTAssertEqual(back.pages[0].height, saved.height)
    }

    /// `XW_WHITEBOARD_OUT=/path/board.xopp scripts/test.sh --filter WriteSample` writes a
    /// whiteboard for `scripts/xournalpp-check.sh` (desktop Xournal++ must open it).
    func testWriteSampleBoardForDesktopCheck() throws {
        let doc = try farBoard()
        _ = try insertElements(
            doc,
            pageIndex: 0,
            elements: [createText(x: 5000, y: 3800, text: "far idea", font: "Sans", size: 24, color: blue)]
        )
        let bytes = try doc.saver.write(doc)
        let back = try read(data: bytes)
        XCTAssertTrue(back.isWhiteboard)
        if let out = ProcessInfo.processInfo.environment["XW_WHITEBOARD_OUT"], !out.isEmpty {
            try bytes.write(to: URL(fileURLWithPath: out))
        }
    }

    // MARK: Helpers

    private func rasterize(_ page: PDFPage, scale: CGFloat) -> CGImage? {
        let box = page.bounds(for: .mediaBox)
        let w = Int(box.width * scale)
        let h = Int(box.height * scale)
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    /// Non-white pixels in a square around `point`, in y-down image pixels.
    private func inkPixels(_ image: CGImage, around point: CGPoint, radius: Int) -> Int {
        let w = image.width
        let h = image.height
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return 0 }
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        // Bitmap memory rows run top-down, like page y.
        let row = Int(point.y)
        let col = Int(point.x)
        var count = 0
        for y in max(0, row - radius)...min(h - 1, row + radius) {
            for x in max(0, col - radius)...min(w - 1, col + radius) {
                let i = (y * w + x) * 4
                if bytes[i] < 245 || bytes[i + 1] < 245 { count += 1 }
            }
        }
        return count
    }
}

/// `scripts/test.sh -c release --filter Perf` gates these. A few thousand strokes on a
/// 12,000 × 9,000 pt board (the web's e2e uses the same numbers).
final class WhiteboardPerfTests: XCTestCase {
    private let scale = 2.0 // 100 % on a 2x screen
    private let viewport = CGRect(x: 0, y: 0, width: 1194, height: 834) // iPad Pro 11 landscape

    private func board(strokes: Int) throws -> XoppDocument {
        let doc = whiteboardDocument()
        doc.saver.verifiesCache = false
        doc.pages[0].growOpenSize(width: 12_000, height: 9_000)
        var elements: [Element] = []
        elements.reserveCapacity(strokes)
        for i in 0..<strokes {
            let x = 60 + Double(i % 60) * 195
            let y = 60 + Double(i / 60) * 170
            let points = (0..<12).map { k in
                StrokePoint(x: x + Double(k) * 8, y: y + sin(Double(k)) * 20, z: -1)
            }
            elements.append(.stroke(Stroke(tool: "pen", color: black, width: 1.41, points: points)))
        }
        _ = try insertElements(doc, pageIndex: 0, elements: elements)
        return doc
    }

    /// Visible tiles plus the one-ring margin the canvas keeps.
    private func tiles(_ view: CGRect, page: Page) -> [TileIndex] {
        TileGrid.tiles(intersecting: view, scale: scale, margin: 1, pageWidth: page.width, pageHeight: page.height)
    }

    func testPerfGrowingTheBoardRepaintsOnlyTheEdgeTiles() throws {
        let doc = try board(strokes: 3_000)
        let page = doc.pages[0]
        // The view is anywhere inside the board; the page then grows by a chunk.
        let view = viewport.offsetBy(dx: 9_500, dy: 7_000)
        let before = tiles(view, page: page)
        let regions = Dictionary(uniqueKeysWithValues: before.map {
            ($0, TileGrid.clippedPageRect(column: $0.column, row: $0.row, scale: scale, pageWidth: page.width, pageHeight: page.height))
        })
        let revision = page.revision
        let grown = try XCTUnwrap(Whiteboard.roomFor(
            pageWidth: page.width,
            pageHeight: page.height,
            view: Box(minX: view.minX, minY: view.minY, maxX: view.maxX + 1000, maxY: view.maxY + 1000)
        ))
        page.growOpenSize(width: grown.width, height: grown.height)
        XCTAssertEqual(page.revision, revision, "growing invalidates no tile by revision")
        let changed = before.filter { index in
            regions[index] != TileGrid.clippedPageRect(
                column: index.column, row: index.row, scale: scale, pageWidth: page.width, pageHeight: page.height
            )
        }
        // Only tiles that were cut short at the old right or bottom edge change.
        let side = TileGrid.pageSize(scale: scale)
        for index in changed {
            let rect = TileGrid.pageRect(column: index.column, row: index.row, scale: scale)
            XCTAssertTrue(rect.maxX > 12_000 || rect.maxY > 9_000, "\(index) is not an edge tile")
        }
        XCTAssertLessThan(changed.count, before.count / 2)
        XCTAssertGreaterThan(side, 0)
    }

    func testPerfTilesInViewStayBoundedOnAnyBoardSize() throws {
        // Memory follows the view, not the board: about the same tiles on a 12,000 pt and a
        // 60,000 pt board, near the middle or far out.
        let small = whiteboardDocument().pages[0]
        small.growOpenSize(width: 12_000, height: 9_000)
        let huge = whiteboardDocument().pages[0]
        huge.growOpenSize(width: 60_000, height: 45_000)
        let side = TileGrid.pageSize(scale: scale)
        let bound = (Int(ceil(viewport.width / side)) + 3) * (Int(ceil(viewport.height / side)) + 3)
        let counts = [
            tiles(viewport.offsetBy(dx: 5_000, dy: 4_000), page: small).count,
            tiles(viewport.offsetBy(dx: 5_000, dy: 4_000), page: huge).count,
            tiles(viewport.offsetBy(dx: 40_000, dy: 30_000), page: huge).count,
        ]
        for count in counts {
            XCTAssertLessThanOrEqual(count, bound, "\(counts)")
        }
        XCTAssertEqual(counts[0], counts[1], "board size does not change the tiles in view")
        let bytes = bound * TileGrid.pixelSize * TileGrid.pixelSize * 4
        XCTAssertLessThan(bytes, 64 * 1024 * 1024, "tiles in view stay under 64 MB")
    }

    func testPerfPaintingTheViewOverThreeThousandStrokes() throws {
        let doc = try board(strokes: 3_000)
        let snapshot = PageSnapshot(page: doc.pages[0])
        let view = viewport.offsetBy(dx: 5_000, dy: 3_000)
        let indexes = TileGrid.tiles(
            intersecting: view, scale: scale, margin: 0, pageWidth: snapshot.width, pageHeight: snapshot.height
        )
        let bitmap = try XCTUnwrap(BitmapContext(width: TileGrid.pixelSize, height: TileGrid.pixelSize))
        let cache = ImageCache()
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for index in indexes {
                PageRenderer.render(
                    snapshot: snapshot,
                    region: TileGrid.pageRect(column: index.column, row: index.row, scale: scale),
                    scale: scale,
                    into: bitmap,
                    cache: cache,
                    assets: PdfAssetBag()
                )
            }
        }
        let ms = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
        print(String(format: "whiteboard view %d tiles over 3000 strokes %.2f ms", indexes.count, ms))
        #if DEBUG
        let limit = Duration.seconds(3)
        #else
        let limit = Duration.milliseconds(150)
        #endif
        XCTAssertLessThan(elapsed, limit)
    }

    func testPerfSavingAThreeThousandStrokeBoard() throws {
        let doc = try board(strokes: 3_000)
        _ = doc.saver.xml(doc)
        // One more stroke far out, then save: the content size is recomputed and written.
        _ = try insertStroke(doc, pageIndex: 0, stroke: Stroke(
            tool: "pen", color: black, width: 1.41,
            points: [StrokePoint(x: 11_000, y: 8_600, z: -1), StrokePoint(x: 11_200, y: 8_700, z: -1)]
        ))
        let clock = ContinuousClock()
        var data = Data()
        let elapsed = clock.measure { data = doc.saver.xml(doc) }
        let text = String(decoding: data.prefix(400), as: UTF8.self)
        let saved = Whiteboard.savedSize(doc.pages[0], measure: measureTextBox)
        XCTAssertEqual(saved.height, 8822) // 8700 + half the pen width × 1.35 + 1 + 120, rounded up
        XCTAssertTrue(text.contains("<page width=\"\(Int(saved.width))\" height=\"8822\">"), text)
        #if DEBUG
        let limit = Duration.seconds(5)
        #else
        let limit = Duration.milliseconds(250)
        #endif
        XCTAssertLessThan(elapsed, limit)
    }
}
