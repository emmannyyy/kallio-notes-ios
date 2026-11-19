import CoreGraphics
import XCTest
@testable import XoppRender

final class TileGridTests: XCTestCase {
    func testTilePageRectScales() {
        let full = TileGrid.pageRect(column: 0, row: 0, scale: 1)
        XCTAssertEqual(full, CGRect(x: 0, y: 0, width: 512, height: 512))
        let zoomed = TileGrid.pageRect(column: 1, row: 2, scale: 2)
        XCTAssertEqual(zoomed, CGRect(x: 256, y: 512, width: 256, height: 256))
    }

    func testRectOnABoundaryHitsBothTiles() {
        let tiles = TileGrid.tiles(intersecting: CGRect(x: 500, y: 10, width: 20, height: 10), scale: 1)
        XCTAssertEqual(tiles, [
            TileIndex(column: 0, row: 0),
            TileIndex(column: 1, row: 0),
        ])
    }

    func testMarginAddsNeighboursAndClampsAtZero() {
        let tiles = TileGrid.tiles(intersecting: CGRect(x: 10, y: 10, width: 20, height: 20), scale: 1, margin: 1)
        XCTAssertEqual(tiles, [
            TileIndex(column: 0, row: 0),
            TileIndex(column: 1, row: 0),
            TileIndex(column: 0, row: 1),
            TileIndex(column: 1, row: 1),
        ])
        let around = TileGrid.tiles(intersecting: CGRect(x: 600, y: 600, width: 10, height: 10), scale: 1, margin: 1)
        XCTAssertEqual(around.count, 9)
        XCTAssertTrue(around.contains(TileIndex(column: 0, row: 0)))
        XCTAssertTrue(around.contains(TileIndex(column: 2, row: 2)))
    }

    func testPageRectRoundTripsToTheSameTile() {
        let rect = TileGrid.pageRect(column: 3, row: 4, scale: 2)
        let hit = TileGrid.tiles(intersecting: CGRect(x: rect.minX + 1, y: rect.minY + 1, width: 2, height: 2), scale: 2)
        XCTAssertEqual(hit, [TileIndex(column: 3, row: 4)])
    }

    func testColumnsStopAtThePageEdgeAndTheLastTileIsClipped() {
        let covering = CGRect(x: -100, y: -100, width: 2000, height: 2000)
        let tiles = TileGrid.tiles(
            intersecting: covering,
            scale: 1,
            margin: 3,
            pageWidth: 600,
            pageHeight: 600
        )
        XCTAssertEqual(Set(tiles.map(\.column)), [0, 1])
        XCTAssertEqual(Set(tiles.map(\.row)), [0, 1])
        let edge = TileGrid.clippedPageRect(column: 1, row: 1, scale: 1, pageWidth: 600, pageHeight: 600)
        XCTAssertEqual(edge?.width ?? 0, 88, accuracy: 0.001)
        XCTAssertEqual(edge?.height ?? 0, 88, accuracy: 0.001)
        XCTAssertNil(TileGrid.clippedPageRect(column: 2, row: 0, scale: 1, pageWidth: 600, pageHeight: 600))
        let exact = TileGrid.tiles(
            intersecting: covering,
            scale: 1,
            margin: 2,
            pageWidth: 512,
            pageHeight: 512
        )
        XCTAssertEqual(exact, [TileIndex(column: 0, row: 0)])
    }

    func testEmptyAndNegativeRects() {
        XCTAssertTrue(TileGrid.tiles(intersecting: CGRect(x: 0, y: 0, width: 0, height: 10), scale: 1).isEmpty)
        XCTAssertTrue(TileGrid.tiles(intersecting: CGRect(x: -40, y: -40, width: 10, height: 10), scale: 1).isEmpty)
        XCTAssertTrue(TileGrid.tiles(intersecting: CGRect(x: 0, y: 0, width: 10, height: 10), scale: 0).isEmpty)
        let clipped = TileGrid.tiles(intersecting: CGRect(x: -20, y: 10, width: 40, height: 10), scale: 1)
        XCTAssertEqual(clipped, [TileIndex(column: 0, row: 0)])
    }
}
