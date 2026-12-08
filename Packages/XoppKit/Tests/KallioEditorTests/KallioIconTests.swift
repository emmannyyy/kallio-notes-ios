import CoreGraphics
import XCTest
@testable import KallioEditor

final class KallioIconTests: XCTestCase {
    func testEveryIconHasAPathWhoseInkStaysInItsBox() {
        // An offset box too, so a path that ignores the origin is caught.
        for box in [CGRect(x: 0, y: 0, width: 24, height: 24), CGRect(x: 100, y: 40, width: 22, height: 22)] {
            let roomy = box.insetBy(dx: -0.01, dy: -0.01)
            for icon in KallioIcon.allCases {
                let path = icon.path(in: box)
                XCTAssertFalse(path.isEmpty, "\(icon)")
                let ink = path.copy(
                    strokingWithWidth: KallioIcon.lineWidth(forSide: box.width),
                    lineCap: KallioIcon.lineCap,
                    lineJoin: KallioIcon.lineJoin,
                    miterLimit: 10
                )
                XCTAssertTrue(roomy.contains(ink.boundingBoxOfPath), "\(icon) \(ink.boundingBoxOfPath) in \(box)")
                if let fill = icon.fillPath(in: box) {
                    XCTAssertTrue(roomy.contains(fill.boundingBoxOfPath), "\(icon) fill")
                }
            }
        }
    }

    func testOnlyTheFilledGlyphsHaveAFill() {
        let box = CGRect(x: 0, y: 0, width: 24, height: 24)
        let filled = KallioIcon.allCases.filter { $0.fillPath(in: box) != nil }
        XCTAssertEqual(Set(filled), [.starFilled, .folderFilled, .bookmarkFilled, .editPoints])
    }

    func testStrokeMetrics() {
        XCTAssertEqual(KallioIcon.viewBoxSize, 24)
        XCTAssertEqual(KallioIcon.strokeWidth, 1.8)
        XCTAssertEqual(KallioIcon.lineWidth(forSide: 48), 3.6, accuracy: 1e-9)
    }

    /// The icons were drawn with Apple's continuous corner; the radius reaches 1.53 radii along each edge.
    func testRoundedRectanglesKeepTheContinuousCorner() {
        var points: [CGPoint] = []
        KallioIcon.sidebar.path(in: CGRect(x: 0, y: 0, width: 24, height: 24)).applyWithBlock { element in
            if element.pointee.type == .addLineToPoint { points.append(element.pointee.points[0]) }
        }
        // `sidebar` is a 16 × 16 square at (4, 4), radius 2, then the divider.
        XCTAssertEqual(points[0].x, 20, accuracy: 1e-9)
        XCTAssertEqual(points[0].y, 20 - 1.5286649 * 2, accuracy: 1e-6)
    }
}
