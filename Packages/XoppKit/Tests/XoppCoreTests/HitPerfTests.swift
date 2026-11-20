import XCTest
@testable import XoppCore

/// A lasso on a dense page must reject strokes by their box. Release limit is 20 ms.
final class HitPerfTests: XCTestCase {
    func testLassoOverFiveThousandStrokes() {
        var elements: [Element] = []
        elements.reserveCapacity(5_000)
        for i in 0..<5_000 {
            let x = Double(i % 100) * 12
            let y = Double(i / 100) * 12
            var points: [StrokePoint] = []
            points.reserveCapacity(40)
            for k in 0..<40 {
                points.append(StrokePoint(x: x + Double(k) * 0.2, y: y, z: -1))
            }
            elements.append(.stroke(Stroke(tool: "pen", color: black, width: 1.5, points: points)))
        }
        var poly: [Pt] = []
        poly.reserveCapacity(360)
        for k in 0..<360 {
            let t = Double(k) / 360 * Double.pi * 2
            poly.append(Pt(x: 8_000 + cos(t) * 30, y: 8_000 + sin(t) * 20))
        }
        let clock = ContinuousClock()
        var hits: [Int] = []
        let elapsed = clock.measure {
            hits = indexesInLasso(elements, poly, measure: { _ in TextSize(width: 1, height: 1) })
        }
        XCTAssertTrue(hits.isEmpty)
        #if DEBUG
        let limit = Duration.seconds(5)
        #else
        let limit = Duration.milliseconds(20)
        #endif
        XCTAssertLessThan(elapsed, limit)
    }
}
