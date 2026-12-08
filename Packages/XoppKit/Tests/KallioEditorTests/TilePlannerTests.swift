import CoreGraphics
import KallioEditor
import XCTest
import XoppRender

final class TilePlannerTests: XCTestCase {
    private let width = 595.28
    private let height = 841.89
    private let scale = 2.0

    private var topHalf: CGRect { CGRect(x: 0, y: 0, width: width, height: height / 2) }

    private func specs(_ visible: CGRect) -> [TileLayerController.Spec] {
        TilePlanner.specs(pageWidth: width, pageHeight: height, visible: visible, scale: scale)
    }

    func testCoversEveryPointOfTheVisibleRect() {
        let regions = specs(topHalf).map(\.region)
        var y = topHalf.minY
        while y < topHalf.maxY {
            var x = topHalf.minX
            while x < topHalf.maxX {
                XCTAssertTrue(regions.contains { $0.contains(CGPoint(x: x, y: y)) }, "uncovered (\(x), \(y))")
                x += 7.3
            }
            y += 7.3
        }
        // The far corner of the visible rect is covered too.
        XCTAssertTrue(regions.contains { $0.contains(CGPoint(x: topHalf.maxX - 0.001, y: topHalf.maxY - 0.001)) })
    }

    func testNoTileLiesEntirelyOutsideTheViewportPlusOneTile() {
        let side = CGFloat(TileGrid.pageSize(scale: scale))
        let grown = topHalf.insetBy(dx: -side, dy: -side)
        for spec in specs(topHalf) {
            XCTAssertTrue(spec.region.intersects(grown), "\(spec.index) is outside the margin")
        }
    }

    func testMarksExactlyTheTilesOutsideTheViewportAsMargin() {
        let all = specs(topHalf)
        XCTAssertTrue(all.contains { $0.inMargin })
        XCTAssertTrue(all.contains { !$0.inMargin })
        for spec in all {
            let meets = spec.region.intersection(topHalf)
            let touches = !meets.isNull && meets.width > 0 && meets.height > 0
            XCTAssertEqual(spec.inMargin, !touches, "\(spec.index)")
        }
    }

    func testPixelSizesFitATileAndRoundUp() {
        for spec in specs(topHalf) {
            XCTAssertLessThanOrEqual(spec.pixelWidth, TileGrid.pixelSize)
            XCTAssertLessThanOrEqual(spec.pixelHeight, TileGrid.pixelSize)
            XCTAssertEqual(spec.pixelWidth, TilePlanner.tilePixels(spec.region.width, scale: scale))
            XCTAssertEqual(spec.pixelHeight, TilePlanner.tilePixels(spec.region.height, scale: scale))
            XCTAssertEqual(spec.scale, scale)
        }
    }

    func testNoViewportMeansNoTiles() {
        XCTAssertTrue(specs(.null).isEmpty)
        XCTAssertTrue(specs(.zero).isEmpty)
    }

    func testAViewportJustAboveThePageReturnsRowZeroInTheMargin() {
        // The viewport ends 16 pt above the page's top edge (the page gap).
        let above = specs(CGRect(x: 0, y: -416, width: width, height: 400))
        XCTAssertFalse(above.isEmpty)
        XCTAssertTrue(above.allSatisfy { $0.inMargin })
        XCTAssertTrue(above.allSatisfy { $0.index.row == 0 })
    }

    func testTilePixels() {
        XCTAssertEqual(TilePlanner.tilePixels(10.25, scale: 2), 21)
        XCTAssertEqual(TilePlanner.tilePixels(0.0001, scale: 1), 1)
    }
}
