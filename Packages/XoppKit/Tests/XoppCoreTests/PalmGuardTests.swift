import XCTest
@testable import XoppCore

/// Port of `ui/palm.test.ts`. Every rule is a table row.
final class PalmGuardTests: XCTestCase {
    func testRule1FingerDraws() {
        let rows: [(Bool, Bool, Bool)] = [
            (false, false, true),
            (true, false, false),
            (true, true, true),
            (false, true, true),
        ]
        for (penSeen, allow, draws) in rows {
            XCTAssertEqual(fingerDraws(penSeen, allow), draws)
        }
    }

    func testRule2PanSlop() {
        XCTAssertFalse(panStarted(PalmPoint(x: 0, y: 0), PalmPoint(x: 7, y: 0)))
        XCTAssertFalse(panStarted(PalmPoint(x: 0, y: 0), PalmPoint(x: 5, y: 5)))
        XCTAssertTrue(panStarted(PalmPoint(x: 0, y: 0), PalmPoint(x: 8, y: 0)))
        XCTAssertTrue(panStarted(PalmPoint(x: 10, y: 10), PalmPoint(x: 10, y: 30)))
    }

    func testRule2PinchSlop() {
        let origin = PalmPoint(x: 0, y: 0)
        XCTAssertFalse(pinchStarted(startDistance: 100, distance: 105, startMid: origin, mid: PalmPoint(x: 3, y: 3)))
        XCTAssertTrue(pinchStarted(startDistance: 100, distance: 106, startMid: origin, mid: origin))
        XCTAssertTrue(pinchStarted(startDistance: 100, distance: 94, startMid: origin, mid: origin))
        XCTAssertTrue(pinchStarted(startDistance: 100, distance: 102, startMid: origin, mid: PalmPoint(x: 8, y: 0)))
        XCTAssertFalse(pinchStarted(startDistance: 100, distance: 102, startMid: origin, mid: PalmPoint(x: 4, y: 4)))
    }

    func testRule3Rollback() {
        func g(_ startedAt: Double, _ active: Bool, _ moved: Double, _ zoomed: Bool = false, _ endedAt: Double? = nil) -> TouchGestureState {
            TouchGestureState(startedAt: startedAt, active: active, endedAt: endedAt, moved: moved, zoomed: zoomed)
        }
        XCTAssertFalse(shouldRollBack(nil, penAt: 1000))
        XCTAssertTrue(shouldRollBack(g(1000, false, 400, true, 1100), penAt: 1200))
        XCTAssertTrue(shouldRollBack(g(1000, false, 400, false, 1100), penAt: 1250))
        XCTAssertTrue(shouldRollBack(g(1000, true, 400, true), penAt: 1250))
        XCTAssertTrue(shouldRollBack(g(1000, true, 400, true), penAt: 2000))
        XCTAssertTrue(shouldRollBack(g(1000, true, 400), penAt: 1999))
        XCTAssertTrue(shouldRollBack(g(0, true, 20), penAt: 5000))
        XCTAssertTrue(shouldRollBack(g(0, true, 47.9), penAt: 5000))
        XCTAssertFalse(shouldRollBack(g(0, true, 48), penAt: 5000))
        XCTAssertFalse(shouldRollBack(g(0, true, 400), penAt: 5000))
        XCTAssertFalse(shouldRollBack(g(0, true, 20, true), penAt: 5000))
        XCTAssertFalse(shouldRollBack(g(1000, false, 600, false, 2500), penAt: 2600))
        XCTAssertFalse(shouldRollBack(g(1000, false, 0, false, 1100), penAt: 1400))
        XCTAssertTrue(shouldRollBack(g(0, false, 10, false, 3000), penAt: 3200))
        XCTAssertFalse(shouldRollBack(g(0, false, 10, false, 3000), penAt: 3300))
        XCTAssertFalse(shouldRollBack(g(0, false, 10, true, 3000), penAt: 3200))
    }

    func testRule4PenQuiet() {
        XCTAssertFalse(rejectTouch(time: 1000, lastPenAt: nil))
        XCTAssertFalse(rejectTouch(time: 1000, lastPenAt: 600))
        XCTAssertFalse(rejectTouch(time: 1000, lastPenAt: 700))
        XCTAssertTrue(rejectTouch(time: 1000, lastPenAt: 800))
        XCTAssertTrue(rejectTouch(time: 1000, lastPenAt: 701))
        XCTAssertTrue(rejectTouch(time: 1000, lastPenAt: 1000))
    }

    func testRule5PalmSize() {
        XCTAssertFalse(rejectTouch(width: 20, height: 20, time: 0, lastPenAt: nil))
        XCTAssertFalse(rejectTouch(width: 59, height: 40, time: 0, lastPenAt: nil))
        XCTAssertFalse(rejectTouch(width: 60, height: 10, time: 0, lastPenAt: nil))
        XCTAssertFalse(rejectTouch(width: 89, height: 40, time: 0, lastPenAt: nil))
        XCTAssertTrue(rejectTouch(width: 90, height: 10, time: 0, lastPenAt: nil))
        XCTAssertTrue(rejectTouch(width: 10, height: 120, time: 0, lastPenAt: nil))
    }

    func testTaps() {
        XCTAssertTrue(isTap(startedAt: 0, endedAt: 120, maxMove: 2))
        XCTAssertTrue(isTap(startedAt: 0, endedAt: 250, maxMove: 7.9))
        XCTAssertFalse(isTap(startedAt: 0, endedAt: 260, maxMove: 0))
        XCTAssertFalse(isTap(startedAt: 0, endedAt: 100, maxMove: 8))
    }

    func testTapAllowed() {
        XCTAssertTrue(tapAllowed(TapInfo(startedAt: 5000, fingers: 2, spread: 120), lastPenAt: nil))
        XCTAssertTrue(tapAllowed(TapInfo(startedAt: 5000, fingers: 2, spread: 120), lastPenAt: 3999))
        XCTAssertFalse(tapAllowed(TapInfo(startedAt: 5000, fingers: 2, spread: 120), lastPenAt: 4001))
        XCTAssertFalse(tapAllowed(TapInfo(startedAt: 5000, fingers: 3, spread: 0), lastPenAt: 4500))
        XCTAssertTrue(tapAllowed(TapInfo(startedAt: 5000, fingers: 3, spread: 0), lastPenAt: 3000))
        XCTAssertFalse(tapAllowed(TapInfo(startedAt: 5000, fingers: 2, spread: 39), lastPenAt: nil))
        XCTAssertTrue(tapAllowed(TapInfo(startedAt: 5000, fingers: 2, spread: 40), lastPenAt: nil))
        XCTAssertTrue(tapAllowed(TapInfo(startedAt: 5000, fingers: 2, spread: 500), lastPenAt: nil))
        XCTAssertFalse(tapAllowed(TapInfo(startedAt: 5000, fingers: 2, spread: 501), lastPenAt: nil))
    }

    func testRevealTapAllowed() {
        XCTAssertTrue(revealTapAllowed(startedAt: 5000, lastPenAt: nil))
        XCTAssertFalse(revealTapAllowed(startedAt: 5000, lastPenAt: 4200))
        XCTAssertTrue(revealTapAllowed(startedAt: 5000, lastPenAt: 4000))
    }
}
