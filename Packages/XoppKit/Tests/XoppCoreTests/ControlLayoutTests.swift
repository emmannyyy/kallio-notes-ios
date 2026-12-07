import XCTest
@testable import XoppCore

/// Button fit: wrapping rows and 44 pt touch targets.
final class ControlLayoutTests: XCTestCase {
    func testOneRowWhenEverythingFits() {
        let frames = wrapRows(widths: [44, 60, 44], height: 44, maxWidth: 156, spacing: 4, rowSpacing: 4)
        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 44, height: 44),
            CGRect(x: 48, y: 0, width: 60, height: 44),
            CGRect(x: 112, y: 0, width: 44, height: 44),
        ])
        XCTAssertEqual(boundingSize(frames), CGSize(width: 156, height: 44))
    }

    func testWrapsOnePointShortAndNeverPassesTheWidth() {
        let frames = wrapRows(widths: [44, 60, 44], height: 44, maxWidth: 155, spacing: 4, rowSpacing: 6)
        XCTAssertEqual(frames[2], CGRect(x: 0, y: 50, width: 44, height: 44))
        XCTAssertEqual(boundingSize(frames), CGSize(width: 108, height: 94))
        let many = wrapRows(widths: Array(repeating: 70, count: 9), height: 44, maxWidth: 304, spacing: 4, rowSpacing: 4)
        XCTAssertTrue(many.allSatisfy { $0.maxX <= 304 && $0.minX >= 0 })
        for (index, frame) in many.enumerated() {
            XCTAssertFalse(many.dropFirst(index + 1).contains { $0.intersects(frame) })
        }
    }

    func testAnOversizedItemIsCutToTheWidthOnItsOwnRow() {
        let frames = wrapRows(widths: [44, 500, 44], height: 44, maxWidth: 200, spacing: 4, rowSpacing: 4)
        XCTAssertEqual(frames[1], CGRect(x: 0, y: 48, width: 200, height: 44))
        XCTAssertEqual(frames[2].minY, 96)
        XCTAssertEqual(boundingSize([]), .zero)
    }

    func testSmallControlsGetAFortyFourPointTarget() {
        let swatches = [CGRect(x: 8, y: 8, width: 24, height: 24), CGRect(x: 36, y: 8, width: 24, height: 24)]
        // On a control: that one.
        XCTAssertEqual(touchTarget(at: CGPoint(x: 10, y: 10), frames: swatches), 0)
        // Just under a 24 pt swatch, inside its 44 pt square.
        XCTAssertEqual(touchTarget(at: CGPoint(x: 20, y: 40), frames: swatches), 0)
        // In the 4 pt gap between two: the nearer centre.
        XCTAssertEqual(touchTarget(at: CGPoint(x: 33, y: 20), frames: swatches), 0)
        XCTAssertEqual(touchTarget(at: CGPoint(x: 35, y: 20), frames: swatches), 1)
        // Too far from both.
        XCTAssertNil(touchTarget(at: CGPoint(x: 20, y: 60), frames: swatches))
        XCTAssertNil(touchTarget(at: .zero, frames: []))
    }

    func testAControlThatIsAlreadyLargeEnoughDoesNotGrow() {
        let button = [CGRect(x: 0, y: 0, width: 120, height: 44)]
        XCTAssertNil(touchTarget(at: CGPoint(x: 60, y: 45), frames: button))
        XCTAssertNil(touchTarget(at: CGPoint(x: 121, y: 20), frames: button))
    }
}
