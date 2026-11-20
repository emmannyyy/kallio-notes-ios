import XCTest
@testable import XoppCore

final class TouchCommandTests: XCTestCase {
    func testPinchAndSwipeThresholds() {
        XCTAssertEqual(classifyThreeFinger(ThreeFingerMotion(startSpread: 100, endSpread: 131, dx: 0, dy: 0)), .paste)
        XCTAssertEqual(classifyThreeFinger(ThreeFingerMotion(startSpread: 100, endSpread: 74, dx: 0, dy: 0)), .copy)
        XCTAssertEqual(classifyThreeFinger(ThreeFingerMotion(startSpread: 40, endSpread: 40, dx: -71, dy: 10)), .undo)
        XCTAssertEqual(classifyThreeFinger(ThreeFingerMotion(startSpread: 40, endSpread: 40, dx: 71, dy: 0)), .redo)
        XCTAssertNil(classifyThreeFinger(ThreeFingerMotion(startSpread: 40, endSpread: 40, dx: 71, dy: 40)))
    }

    func testTapRules() {
        let quiet = FingerTap(startedAt: 5000, endedAt: 5200, maxMove: 2, fingers: 2, spread: 80, lastPenAt: 4500)
        XCTAssertNil(classifyFingerTap(quiet), "a tap within 1 s of the pen is a palm")
        let late = FingerTap(startedAt: 6000, endedAt: 6100, maxMove: 2, fingers: 2, spread: 80, lastPenAt: 4500)
        XCTAssertEqual(classifyFingerTap(late), .undo)
        XCTAssertNil(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 100, maxMove: 0, fingers: 2, spread: 39, lastPenAt: nil)))
        XCTAssertNil(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 100, maxMove: 0, fingers: 2, spread: 501, lastPenAt: nil)))
        XCTAssertEqual(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 100, maxMove: 0, fingers: 2, spread: 40, lastPenAt: nil)), .undo)
        XCTAssertEqual(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 100, maxMove: 0, fingers: 2, spread: 500, lastPenAt: nil)), .undo)
        XCTAssertNil(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 251, maxMove: 0, fingers: 3, spread: 10, lastPenAt: nil)))
        XCTAssertNil(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 100, maxMove: 8, fingers: 3, spread: 10, lastPenAt: nil)))
        XCTAssertEqual(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 250, maxMove: 7.9, fingers: 3, spread: 10, lastPenAt: nil)), .redo)
        XCTAssertNil(classifyFingerTap(FingerTap(startedAt: 0, endedAt: 100, maxMove: 0, fingers: 2, spread: 80, lastPenAt: nil, palmDown: true)))
    }

    /// Three small contacts that slide while, or just after, the pen is down are not an undo.
    func testSlidingPalmDoesNotCommand() {
        let during = FingerContact(penDown: true, width: 24, height: 24, time: 8_000, lastPenAt: 7_900)
        XCTAssertTrue(fingerContactBlocksCommand(during), "fingers down, pen down, then a swipe")
        let justAfter = FingerContact(penDown: false, width: 24, height: 24, time: 10_500, lastPenAt: 10_000)
        XCTAssertTrue(fingerContactBlocksCommand(justAfter), "fingers down 500 ms after pen-up")
        let later = FingerContact(penDown: false, width: 24, height: 24, time: 12_000, lastPenAt: 10_000)
        XCTAssertFalse(fingerContactBlocksCommand(later))
        let palm = FingerContact(penDown: false, width: 90, height: 40, time: 12_000, lastPenAt: nil)
        XCTAssertTrue(fingerContactBlocksCommand(palm))
    }
}
