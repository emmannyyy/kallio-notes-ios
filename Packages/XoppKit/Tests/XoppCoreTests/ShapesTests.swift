import XCTest
@testable import XoppCore

/// Port of `ink/shapes.test.ts`.
final class ShapesTests: XCTestCase {
    private let blue = Rgba(r: 51, g: 51, b: 204)

    func testDrawsALineAsTwoPoints() {
        XCTAssertEqual(
            shapePath(.line, Pt(x: 0, y: 0), Pt(x: 10, y: 5), 1),
            [Pt(x: 0, y: 0), Pt(x: 10, y: 5)]
        )
    }

    func testClosesARectangle() {
        let pts = shapePath(.rect, Pt(x: 1, y: 2), Pt(x: 11, y: 22), 1)
        XCTAssertEqual(pts.count, 5)
        XCTAssertEqual(pts[0], pts[4])
        XCTAssertEqual(pts[2], Pt(x: 11, y: 22))
    }

    func testPutsTheArrowHeadBehindTheTip() {
        let pts = shapePath(.arrow, Pt(x: 0, y: 0), Pt(x: 100, y: 0), 1.41)
        XCTAssertEqual(pts.count, 5)
        XCTAssertEqual(pts[1], Pt(x: 100, y: 0))
        XCTAssertLessThan(pts[2].x, 100)
        XCTAssertEqual(sign(pts[2].y), -sign(pts[4].y))
        XCTAssertNotEqual(pts[2].y, 0)
    }

    func testGivesADoubleArrowAHeadAtEachEnd() {
        let pts = shapePath(.doubleArrow, Pt(x: 0, y: 0), Pt(x: 100, y: 0), 1)
        XCTAssertGreaterThan(pts[0].x, 0)
        XCTAssertEqual(pts[1], Pt(x: 0, y: 0))
        XCTAssertLessThan(pts[pts.count - 1].x, 100)
    }

    func testKeepsAnEllipseInsideItsBox() {
        let pts = shapePath(.ellipse, Pt(x: 0, y: 0), Pt(x: 40, y: 20), 1)
        for point in pts {
            XCTAssertGreaterThanOrEqual(point.x, -1e-9)
            XCTAssertLessThanOrEqual(point.x, 40 + 1e-9)
            XCTAssertGreaterThanOrEqual(point.y, -1e-9)
            XCTAssertLessThanOrEqual(point.y, 20 + 1e-9)
        }
        expectClose(pts[0].x, pts[pts.count - 1].x)
    }

    func testSnapsAConstrainedLineTo15DegreesAndABoxToASquare() {
        let end = constrainEnd(.line, Pt(x: 0, y: 0), Pt(x: 100, y: 3))
        expectClose(end.y, 0)
        expectClose(end.x, hypot(100, 3))
        XCTAssertEqual(constrainEnd(.rect, Pt(x: 0, y: 0), Pt(x: 30, y: -10)), Pt(x: 30, y: -30))
    }

    func testSavesShapesAsPlainPenStrokesWithoutPressure() {
        let stroke = shapeStroke(.rect, Pt(x: 0, y: 0), Pt(x: 5, y: 5), blue, 1.41)
        XCTAssertEqual(stroke.tool, "pen")
        XCTAssertTrue(stroke.points.allSatisfy { $0.z == -1 })
        XCTAssertEqual(stroke.width, 1.41)
    }

    func testIgnoresATap() {
        XCTAssertFalse(isShapeLargeEnough(Pt(x: 0, y: 0), Pt(x: 0.5, y: 0.5)))
    }

    func testDrawsACircleFromItsCentre() {
        let pts = shapePath(.circle, Pt(x: 50, y: 50), Pt(x: 60, y: 50), 1)
        for point in pts {
            expectClose(hypot(point.x - 50, point.y - 50), 10)
        }
    }

    func testPutsTheAxesOriginAtTheBottomLeft() {
        let pts = axesPath(Pt(x: 10, y: 10), Pt(x: 110, y: 90), 1)
        XCTAssertTrue(pts.contains(Pt(x: 10, y: 90)))
        XCTAssertTrue(pts.contains(Pt(x: 10, y: 10)))
        XCTAssertTrue(pts.contains(Pt(x: 110, y: 90)))
    }

    func testRunsASplineThroughEveryPoint() {
        let knots = [Pt(x: 0, y: 0), Pt(x: 50, y: 40), Pt(x: 100, y: 0)]
        let pts = splinePath(knots)
        for knot in knots {
            XCTAssertTrue(pts.contains { hypot($0.x - knot.x, $0.y - knot.y) < 1e-9 })
        }
        XCTAssertGreaterThan(pts.count, 20)
    }

    func testFillsAHighlighterBox() {
        let box = highlightStroke(.rect, Pt(x: 0, y: 0), Pt(x: 40, y: 10), blue, 8.5)
        XCTAssertEqual(box.tool, "highlighter")
        XCTAssertEqual(box.fill, highlightFill)
        XCTAssertEqual(box.points.count, 5)
        let bar = highlightStroke(.line, Pt(x: 0, y: 0), Pt(x: 40, y: 0), blue, 8.5)
        XCTAssertEqual(bar.width, 8.5)
        XCTAssertEqual(bar.fill, -1)
    }

    func testNonFiniteFillDoesNotTrap() {
        XCTAssertEqual(shapeFill("rect", .nan), -1)
        XCTAssertEqual(shapeFill("rect", .infinity), -1)
        XCTAssertEqual(shapeFill("line", 10), -1)
    }

    /// SHP-08: closed shapes take the fill, open ones (line, arrows, axes) never do.
    func testFillsClosedShapesOnly() {
        let a = Pt(x: 10, y: 10), b = Pt(x: 80, y: 60)
        for kind in [ShapeKind.rect, .ellipse, .circle] {
            XCTAssertEqual(shapeStroke(kind, a, b, blue, 1.41, 128).fill, 128, kind.rawValue)
        }
        for kind in [ShapeKind.line, .arrow, .doubleArrow, .axes] {
            XCTAssertEqual(shapeStroke(kind, a, b, blue, 1.41, 128).fill, -1, kind.rawValue)
        }
        XCTAssertEqual(shapeStroke(.rect, a, b, blue, 1.41, -1).fill, -1, "Fill off")
        XCTAssertEqual(shapeFill("rect", 300), 255)
    }

    /// PEN-06: hold-to-snap closed kinds share the closed set; the fill is written as `fill` and read back.
    func testSnappedFillRoundTripsThroughXopp() throws {
        for kind in [RecognizedKind.rect, .circle, .ellipse, .triangle, .polygon] {
            XCTAssertEqual(shapeFill(kind.rawValue, 96), 96, kind.rawValue)
        }
        XCTAssertEqual(shapeFill(RecognizedKind.line.rawValue, 96), -1)
        XCTAssertEqual(shapeFill(RecognizedKind.arc.rawValue, 96), -1)
        let raw = pathStroke(.pen, [Pt(x: 0, y: 0), Pt(x: 40, y: 0), Pt(x: 40, y: 30), Pt(x: 0, y: 0)], blue, 1.41, dashes: [6, 3])
        let filled = withFill(raw, 96)
        XCTAssertEqual(filled.fill, 96)
        XCTAssertEqual(filled.points, raw.points)
        XCTAssertEqual(filled.dashes, raw.dashes)
        let node = strokeToNode(filled)
        XCTAssertEqual(node.value(forAttribute: "fill"), "96")
        XCTAssertEqual(try parseStroke(node).fill, 96)
        XCTAssertNil(strokeToNode(raw).value(forAttribute: "fill"))
        XCTAssertEqual(try parseStroke(strokeToNode(raw)).fill, -1)
    }
}

private func sign(_ value: Double) -> Double {
    if value > 0 { return 1 }
    if value < 0 { return -1 }
    return 0
}
