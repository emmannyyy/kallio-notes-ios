import XCTest
@testable import XoppCore

/// Port of `ink/squiggle.test.ts`. "mmm", "www" and a zigzag underline stay ink.
final class SquiggleTests: XCTestCase {
    private let measure: TextMeasure = { _ in TextSize(width: 40, height: 16) }

    func testTreatsADenseScratchOutAsASquiggle() {
        let points = hatch()
        XCTAssertTrue(isSquiggle(points))
        let text = TextBox(
            kind: .text,
            font: "Sans",
            size: 12,
            color: Rgba(r: 0, g: 0, b: 0),
            matrix: .translation(x: 12, y: 30),
            text: "Hi"
        )
        let hits = squiggleTargets(points, [.stroke(pen(15, 20, 45, 80)), .text(text)], measure: measure)
        XCTAssertEqual(hits, [0, 1])
    }

    func testIgnoresAStraightLine() {
        XCTAssertFalse(isSquiggle([
            SquigglePoint(x: 0, y: 0),
            SquigglePoint(x: 100, y: 0),
            SquigglePoint(x: 200, y: 0),
        ]))
    }

    func testIgnoresHandwritingLikeMmmWwwAndAZigzagUnderline() {
        XCTAssertFalse(isSquiggle(wave(humps: 3, width: 90, amplitude: 8)))
        XCTAssertFalse(isSquiggle(wave(humps: 3, width: 80, amplitude: 10, samples: 48)))
        var underline: [SquigglePoint] = []
        for i in 0..<40 {
            underline.append(SquigglePoint(x: Double(i) * 3, y: i % 2 == 0 ? 20 : 26))
        }
        XCTAssertFalse(isSquiggle(underline))
    }

    func testRejectsASlowScribble() {
        let points = hatch()
        let times = points.indices.map { Double($0) * 40 }
        XCTAssertGreaterThan(times[times.count - 1] - times[0], 1500)
        XCTAssertFalse(isSquiggle(points, times: times))
        XCTAssertTrue(isSquiggle(points, times: [0, 400]))
    }

    func testKeepsTheStrokeWhenTheScribbleCrossesNothing() {
        XCTAssertNil(squiggleTargets(hatch(), [.stroke(pen(400, 400, 420, 420))], measure: measure))
    }

    func testTreatsAFastLeftRightScratchAsASquiggle() {
        var points: [SquigglePoint] = []
        for pass in 0..<6 {
            for i in 0...10 {
                let t = pass % 2 == 0 ? Double(i) / 10 : 1 - Double(i) / 10
                points.append(SquigglePoint(x: 100 + t * 60, y: 200 + Double(pass) * 1.5 + sin(Double(i))))
            }
        }
        XCTAssertTrue(isSquiggle(points, times: [0, 700]))
        XCTAssertEqual(squiggleTargets(points, [.stroke(pen(105, 202, 150, 204))], measure: measure), [0])
    }

    func testDoesNotDeleteAStrokeWhoseBoxItOverlapsButWhoseInkItMisses() {
        let far = Stroke(
            tool: "pen",
            color: Rgba(r: 255, g: 0, b: 0),
            width: 2,
            points: [
                StrokePoint(x: 0, y: 0, z: -1),
                StrokePoint(x: 200, y: 0, z: -1),
                StrokePoint(x: 200, y: 120, z: -1),
            ]
        )
        XCTAssertNil(squiggleTargets(hatch(), [.stroke(far)], measure: measure))
    }

    func testIgnoresASingleHandwrittenMAndALongMmmm() {
        XCTAssertFalse(isSquiggle(wave(humps: 2, width: 16, amplitude: 6, samples: 30)))
        XCTAssertFalse(isSquiggle(wave(humps: 8, width: 160, amplitude: 8, samples: 120)))
    }
}

private func wave(humps: Double, width: Double, amplitude: Double, samples: Int = 40) -> [SquigglePoint] {
    (0..<samples).map { i in
        let t = Double(i) / Double(samples - 1)
        return SquigglePoint(x: t * width, y: 20 + sin(t * .pi * humps) * amplitude)
    }
}

private func hatch() -> [SquigglePoint] {
    var points: [SquigglePoint] = []
    for row in 0..<14 {
        let y = Double(row * 6 + 10)
        let xs: [Double]
        if row % 2 == 0 {
            xs = stride(from: 10, through: 70, by: 3).map { Double($0) }
        } else {
            xs = stride(from: 70, through: 10, by: -3).map { Double($0) }
        }
        for x in xs { points.append(SquigglePoint(x: x, y: y)) }
    }
    return points
}

private func pen(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Stroke {
    Stroke(
        tool: "pen",
        color: Rgba(r: 255, g: 0, b: 0),
        width: 2,
        points: [StrokePoint(x: x1, y: y1, z: -1), StrokePoint(x: x2, y: y2, z: -1)]
    )
}
