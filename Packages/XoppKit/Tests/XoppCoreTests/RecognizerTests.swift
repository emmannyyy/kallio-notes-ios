import XCTest
@testable import XoppCore

/// Port of `ink/recognize.test.ts`.
final class RecognizerTests: XCTestCase {
    func testStraightensAWobblyLineAndSnapsItLevel() {
        let pts = wobble(polyline([Pt(x: 10, y: 100), Pt(x: 210, y: 104)]), 1.5)
        let shape = recognizeShape(pts, 10)
        XCTAssertEqual(shape?.kind, .line as RecognizedKind?)
        let path = shape!.path
        XCTAssertLessThan(abs(path[0].y - path[1].y), 1e-6)
    }

    func testTurnsARoughLoopIntoACircle() {
        XCTAssertEqual(recognizeShape(wobble(ellipse(100, 100, 60, 57), 2), 10)?.kind, .circle as RecognizedKind?)
    }

    func testKeepsALongOvalAsAnEllipse() {
        XCTAssertEqual(recognizeShape(wobble(ellipse(100, 100, 90, 40), 1.5), 10)?.kind, .ellipse as RecognizedKind?)
    }

    func testSquaresUpAHandDrawnRectangle() {
        let pts = wobble(polyline([
            Pt(x: 20, y: 20), Pt(x: 200, y: 24), Pt(x: 198, y: 120), Pt(x: 22, y: 118), Pt(x: 21, y: 22),
        ]), 1.5)
        let shape = recognizeShape(pts, 10)
        XCTAssertEqual(shape?.kind, .rect as RecognizedKind?)
        let path = shape!.path
        XCTAssertLessThan(abs(path[0].y - path[1].y), 1e-6)
        XCTAssertLessThan(abs(path[1].x - path[2].x), 1e-6)
    }

    func testRecognisesATriangle() {
        let pts = wobble(polyline([
            Pt(x: 100, y: 20), Pt(x: 190, y: 170), Pt(x: 10, y: 170), Pt(x: 100, y: 22),
        ]), 1.5)
        XCTAssertEqual(recognizeShape(pts, 10)?.kind, .triangle as RecognizedKind?)
    }

    func testSmoothsAHalfCircleIntoAnArc() {
        let pts = wobble(ellipse(100, 100, 70, 70, turns: 0.5, n: 50), 1)
        XCTAssertEqual(recognizeShape(pts, 10)?.kind, .arc as RecognizedKind?)
    }

    func testLeavesSmallHandwritingAndScribblesAlone() {
        XCTAssertNil(recognizeShape(polyline([Pt(x: 0, y: 0), Pt(x: 4, y: 3)]), 10))
        let scribble = (0..<60).map { i in Pt(x: Double((i * 37) % 100), y: Double((i * 61) % 80)) }
        XCTAssertNil(recognizeShape(scribble, 10))
    }

    func testSnapsNearDiagonalLinesTo45Degrees() {
        let end = snappedLine(Pt(x: 0, y: 0), Pt(x: 100, y: 97)).1
        XCTAssertLessThan(abs(end.x - end.y), 1e-6)
    }
}

private func wobble(_ pts: [Pt], _ amount: Double) -> [Pt] {
    pts.enumerated().map { i, p in
        Pt(x: p.x + sin(Double(i) * 1.7) * amount, y: p.y + cos(Double(i) * 2.3) * amount)
    }
}

private func polyline(_ corners: [Pt], perSide: Int = 20) -> [Pt] {
    var out: [Pt] = []
    for i in 0..<(corners.count - 1) {
        let a = corners[i]
        let b = corners[i + 1]
        for s in 0..<perSide {
            let t = Double(s) / Double(perSide)
            out.append(Pt(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
    }
    out.append(corners[corners.count - 1])
    return out
}

private func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, turns: Double = 1, n: Int = 80) -> [Pt] {
    (0...n).map { i in
        let t = (Double(i) / Double(n)) * .pi * 2 * turns
        return Pt(x: cx + rx * cos(t), y: cy + ry * sin(t))
    }
}
