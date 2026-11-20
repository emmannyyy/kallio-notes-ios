import CoreGraphics
import XCTest
import XoppCore
@testable import XoppRender

final class PageRendererTests: XCTestCase {
    func testGeneratedPageRendersIdenticallyTwice() throws {
        let page = milestoneLinedDocument().pages[0]
        let first = try render(page)
        let second = try render(page)
        let fraction = PixelCompare.mismatchFraction(
            first,
            second,
            in: CGRect(x: 0, y: 0, width: first.width, height: first.height),
            channelThreshold: 0
        )
        XCTAssertEqual(fraction, 0)
        XCTAssertGreaterThan(first.width, 500)
        XCTAssertGreaterThan(first.height, 800)
        // The top-left of lined paper is the page colour, not a line.
        let corner = first.pixel(x: 8, y: 8)
        XCTAssertEqual(corner.r, 255)
        XCTAssertEqual(corner.g, 255)
        XCTAssertEqual(corner.b, 255)
    }

    func testCullGrowsByHalfTheWidthAndMoreForSquareCaps() {
        let thin = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 10, y: 0, z: -1)]
        )
        let region = CGRect(x: 12, y: -5, width: 20, height: 20)
        XCTAssertFalse(StrokeCull.intersects(thin, region: region, scale: 1))
        let wide = Stroke(
            tool: "pen",
            color: black,
            width: 10,
            points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 10, y: 0, z: -1)],
            cap: .square
        )
        XCTAssertTrue(StrokeCull.intersects(wide, region: region, scale: 1))
        XCTAssertEqual(wide.bounds?.maxWidth, 10)
        let hidden = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 0, y: 400, z: -1), StrokePoint(x: 10, y: 400, z: -1)]
        )
        XCTAssertFalse(StrokeCull.intersects(hidden, region: CGRect(x: 0, y: 0, width: 50, height: 50), scale: 2))
    }

    func testAppendingAStrokeOntoATileMatchesDrawingItLast() throws {
        let scale = 2.0
        let region = CGRect(x: 0, y: 0, width: 80, height: 40)
        let first = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 6, y: 12, z: -1), StrokePoint(x: 70, y: 12, z: -1)]
        )
        let second = Stroke(
            tool: "pen",
            color: Rgba(r: 180, g: 0, b: 0),
            width: 3,
            points: [StrokePoint(x: 10, y: 24, z: -1), StrokePoint(x: 60, y: 28, z: -1)]
        )
        let base = try bitmap(width: 160, height: 80)
        base.fill(white)
        base.setPageTransform(scaleX: scale, scaleY: scale)
        StrokePainter.draw(first, in: base.context)
        let appendedImage = try XCTUnwrap(appendStrokeImage(base: try XCTUnwrap(base.makeImage()), stroke: second, region: region, scale: scale))
        let appended = try bitmap(width: 160, height: 80)
        appended.context.saveGState()
        appended.context.concatenate(appended.context.ctm.inverted())
        appended.context.draw(appendedImage, in: CGRect(x: 0, y: 0, width: 160, height: 80))
        appended.context.restoreGState()

        let full = try bitmap(width: 160, height: 80)
        full.fill(white)
        full.setPageTransform(scaleX: scale, scaleY: scale)
        StrokePainter.draw(first, in: full.context)
        StrokePainter.draw(second, in: full.context)
        let fraction = PixelCompare.mismatchFraction(
            appended,
            full,
            in: CGRect(x: 0, y: 0, width: 160, height: 80),
            channelThreshold: 0
        )
        XCTAssertEqual(fraction, 0)
    }

    private func render(_ page: Page) throws -> BitmapContext {
        let scale = 1.0
        let width = max(1, Int((page.width * scale).rounded()))
        let height = max(1, Int((page.height * scale).rounded()))
        let bitmap = try bitmap(width: width, height: height)
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
            scale: scale,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        return bitmap
    }

    private func bitmap(width: Int, height: Int) throws -> BitmapContext {
        try XCTUnwrap(BitmapContext(width: width, height: height))
    }
}
