import XCTest
@testable import XoppCore

/// Port of `ink/ruler.test.ts`.
final class RulerTests: XCTestCase {
    private var flat: Ruler {
        Ruler(page: 0, x: 100, y: 200, angle: 0, length: 15 * ptPerCm)
    }

    func testReadsTrueCentimetresOnAnA4Page() {
        expectClose(595.28 / ptPerCm, 21, digits: 1)
        XCTAssertEqual(formatCm(10 * ptPerCm), "10.0 cm")
    }

    func testConvertsBetweenPageAndRulerCoordinates() {
        var turned = flat
        turned.angle = .pi / 6
        let p = toPage(turned, 50, 20)
        let back = toLocal(turned, p.x, p.y)
        expectClose(back.s, 50)
        expectClose(back.t, 20)
    }

    func testTellsTheBodyFromTheRotateKnob() {
        let k = knob(flat)
        XCTAssertEqual(hitRuler(flat, k.x, k.y, 1), .rotate as RulerHit?)
        XCTAssertEqual(hitRuler(flat, 150, 210, 1), .body as RulerHit?)
        XCTAssertNil(hitRuler(flat, 150, 150, 1))
    }

    func testLocksAStrokeOntoTheNearerEdge() {
        XCTAssertEqual(snapEdge(flat, 150, 195, 1), -1 as Int?)
        XCTAssertEqual(snapEdge(flat, 150, 200 + rulerThickness + 5, 1), 1 as Int?)
        XCTAssertNil(snapEdge(flat, 150, 150, 1))
        let p = edgePoint(flat, 30, -1, 2)
        expectClose(p.x, 130)
        expectClose(p.y, 199)
    }

    func testSnapsTo15DegreeSteps() {
        expectClose(snapRulerAngle((44 * .pi) / 180), .pi / 4)
        expectClose(snapRulerAngle((40 * .pi) / 180), (40 * .pi) / 180)
    }

    func testNonFiniteDegreesDoNotTrap() {
        XCTAssertEqual(formatDegrees(.nan), "0°")
        XCTAssertEqual(formatDegrees(.infinity), "0°")
    }
}
