import XCTest
import XoppCore
@testable import XoppFind

final class InkContentKeyTests: XCTestCase {
    func testSameStrokesSameKeyOnAnyPage() {
        let a = inkPage([inkStroke(0), inkStroke(40)])
        let b = inkPage([inkLayer([inkStroke(0)]), inkLayer([inkStroke(40)])], width: 700, height: 900)
        XCTAssertEqual(InkContentKey.key(for: a), InkContentKey.key(for: a))
        XCTAssertEqual(InkContentKey.key(for: a), InkContentKey.key(for: b))
        XCTAssertEqual(InkContentKey.key(for: a).count, 64)
    }

    func testChangesWithPointsWidthPressureAndStrokeList() {
        let base = InkContentKey.key(for: inkPage([inkStroke(0), inkStroke(40)]))
        let pressure = Stroke(
            tool: "pen", color: black, width: 1.41,
            points: [StrokePoint(x: 90, y: 80, z: 2.2), StrokePoint(x: 110, y: 100, z: noPressure)]
        )
        let others = [
            [inkStroke(0), inkStroke(40.5)],
            [inkStroke(0), inkStroke(40, width: 2)],
            [inkStroke(0), pressure],
            [inkStroke(0)],
            [inkStroke(0), inkStroke(40), inkStroke(80)],
            [inkStroke(40), inkStroke(0)],
        ].map { InkContentKey.key(for: inkPage($0)) }
        XCTAssertFalse(others.contains(base))
        XCTAssertEqual(Set(others).count, others.count)
    }

    func testIgnoresInkThatIsNotIndexed() {
        let plain = InkContentKey.key(for: inkPage([inkStroke(0)]))
        let busy = inkPage([
            inkLayer([
                inkStroke(0),
                inkStroke(10, tool: "highlighter"),
                inkStroke(20, tool: "eraser"),
                inkStroke(30, kshape: "ellipse"),
                inkStroke(35, kshape: "poly"),
                inkStroke(36, kshape: "arrow"),
                inkStroke(37, kshape: "darrow"),
            ]),
            inkLayer([inkStroke(50)], name: "Tape"),
            inkLayer([inkStroke(60)], visible: false),
        ])
        XCTAssertEqual(InkContentKey.key(for: busy), plain)
        XCTAssertEqual(InkPageSnapshot(page: busy).strokes.count, 1)
        // A line or a curve may be part of the writing.
        XCTAssertEqual(InkPageSnapshot(page: inkPage([inkStroke(0, kshape: "line"), inkStroke(1, kshape: "curve")])).strokes.count, 2)
    }

    func testPageOrderDoesNotChangeKeys() throws {
        let document = try handwritingDocument()
        let keys = document.pages.map { InkContentKey.key(for: $0) }
        let reversed = document.pages.reversed().map { InkContentKey.key(for: $0) }
        XCTAssertEqual(reversed, keys.reversed())
        XCTAssertNotEqual(keys[0], keys[1])
    }

    func testKeySurvivesSaveAndReload() throws {
        // Full-precision coordinates, as a stroke has before it is first saved.
        let stroke = Stroke(
            tool: "pen", color: black, width: 1.0 / 3.0 + 1,
            points: [
                StrokePoint(x: 100.0 / 3.0, y: 200.0 / 7.0, z: 1.0 / 7.0),
                StrokePoint(x: 123.456789012345, y: 80.000000049, z: 2.0 / 3.0),
                StrokePoint(x: 150.1, y: 90.9, z: noPressure),
            ]
        )
        let node = strokeToNode(stroke)
        let reloaded = try parseStroke(node)
        XCTAssertNotEqual(reloaded.points, stroke.points)
        XCTAssertEqual(
            InkContentKey.key(for: inkPage([reloaded])),
            InkContentKey.key(for: inkPage([stroke]))
        )
    }

    /// The key's rounding agrees with writing a number to the file and reading it back.
    func testSavedValueMatchesTheWriterAtEveryMagnitude() {
        var random = SystemRandomNumberGenerator()
        var values: [Double] = [0, -0.0, 1, -1, 99.999999999, 100, 999.9999999999999, 0.000123456785, -1.41]
        for _ in 0..<100_000 {
            let magnitude = pow(10, Double.random(in: -4...5, using: &random))
            values.append(Double.random(in: -1...1, using: &random) * magnitude)
        }
        var different: [Double] = []
        for value in values {
            let reread = Double(formatXoppNumber(value))!
            if InkContentKey.savedValue(value) != InkContentKey.savedValue(reread) { different.append(value) }
        }
        XCTAssertEqual(different, [])
        XCTAssertNotEqual(InkContentKey.savedValue(100.00001), InkContentKey.savedValue(100.00002))
        XCTAssertNotEqual(InkContentKey.savedValue(1.5), InkContentKey.savedValue(15))
        XCTAssertNotEqual(InkContentKey.savedValue(2), InkContentKey.savedValue(-2))
        _ = InkContentKey.savedValue(.infinity)
        _ = InkContentKey.savedValue(.nan)
        _ = InkContentKey.savedValue(1e300)
        _ = InkContentKey.savedValue(5e-324)
    }

    func testNoInkRendersNothing() {
        let empty = inkPage([inkStroke(0, tool: "highlighter")])
        XCTAssertNil(InkPageRaster.render(InkPageSnapshot(page: empty)))
    }

    func testRasterSizeAndRegion() throws {
        let raster = try XCTUnwrap(InkPageRaster.render(InkPageSnapshot(page: inkPage([inkStroke(0)]))))
        XCTAssertEqual(raster.image.height, 1600)
        XCTAssertEqual(raster.image.width, 1131)
        XCTAssertEqual(raster.image.bitsPerPixel, 8)
        XCTAssertEqual(raster.region.height, a4Height, accuracy: 0.5)
        XCTAssertEqual(raster.region.origin, .zero)
    }

    func testBoardSizedPageIsCroppedToItsInk() throws {
        let board = inkPage([inkLayer([inkStroke(3000), inkStroke(3200)])], width: 8000, height: 6000)
        let raster = try XCTUnwrap(InkPageRaster.render(InkPageSnapshot(page: board)))
        XCTAssertGreaterThan(raster.region.minX, 3000)
        XCTAssertLessThan(raster.region.width, 300)
        XCTAssertEqual(Double(raster.image.width) / raster.region.width, 1600 / a4Height, accuracy: 0.01)
    }
}
