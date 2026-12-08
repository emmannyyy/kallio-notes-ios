import CoreGraphics
import KallioEditor
import QuartzCore
import XCTest
import XoppCore
import XoppRender

final class TileAppendTests: XCTestCase {
    private let index = TileIndex(column: 0, row: 0)

    func testWithoutTilesTheOverlayMustStay() {
        let stroke = makeStroke()
        let result = TileLayerController(host: CALayer()).appendStroke(
            stroke, page: page([stroke]), layerIndex: 0, fromRevision: 0, counters: PerfCounters()
        )
        XCTAssertTrue(result.needsTiles)
        XCTAssertFalse(result.committed)
    }

    func testAppendsOntoACurrentTileAndRefusesAStaleOne() throws {
        let stroke = makeStroke()
        let page = page([stroke])
        let counters = PerfCounters()
        let tiles = TileLayerController(host: CALayer())
        tiles.apply([TileLayerController.Spec(
            index: index,
            region: CGRect(x: 0, y: 0, width: 100, height: 100),
            pixelWidth: 100,
            pixelHeight: 100,
            scale: 1,
            inMargin: false
        )])

        // No bitmap yet.
        let missed = tiles.appendStroke(stroke, page: page, layerIndex: 0, fromRevision: page.revision, counters: counters)
        XCTAssertEqual(missed.missed, [index])

        let context = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        tiles.setImage(try XCTUnwrap(context.makeImage()), scale: 1, at: index, revision: page.revision)
        let result = tiles.appendStroke(stroke, page: page, layerIndex: 0, fromRevision: page.revision, counters: counters)
        XCTAssertTrue(result.committed)
        XCTAssertEqual(result.tileCount, 1)
        XCTAssertEqual(counters.snapshot.incrementalCommits, 1)
        XCTAssertEqual(counters.lastCommitTiles, 1)
        XCTAssertEqual(tiles.bytes, 100 * 100 * 4)
    }

    func testOneUnreadyTileReturnsEveryCrossedTile() throws {
        let stroke = makeStroke()
        let page = page([stroke])
        let second = TileIndex(column: 1, row: 0)
        let tiles = TileLayerController(host: CALayer())
        tiles.apply([index, second].map { tile in
            TileLayerController.Spec(
                index: tile,
                region: CGRect(x: tile.column * 30, y: 0, width: 30, height: 100),
                pixelWidth: 30,
                pixelHeight: 100,
                scale: 1,
                inMargin: false
            )
        })
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 30, height: 100, bitsPerComponent: 8, bytesPerRow: 120,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // The first tile is ready, the second has no bitmap yet.
        tiles.setImage(try XCTUnwrap(context.makeImage()), scale: 1, at: index, revision: page.revision)
        let result = tiles.appendStroke(
            stroke, page: page, layerIndex: 0, fromRevision: page.revision, counters: PerfCounters()
        )
        XCTAssertFalse(result.committed)
        XCTAssertEqual(Set(result.missed), [index, second])
    }

    private func makeStroke() -> Stroke {
        Stroke(
            tool: "pen", color: black, width: 2,
            points: [StrokePoint(x: 10, y: 10, z: -1), StrokePoint(x: 60, y: 60, z: -1)]
        )
    }

    private func page(_ strokes: [Stroke]) -> Page {
        Page(
            width: 100,
            height: 100,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [Layer(name: nil, elements: strokes.map { .stroke($0) }, node: XmlElement(name: "layer"))],
            node: XmlElement(name: "page")
        )
    }
}
