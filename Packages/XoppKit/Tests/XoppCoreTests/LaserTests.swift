import XCTest
@testable import XoppCore

/// Port of `xournal-web/src/ink/smallTools.test.ts` (`describe("laser")`)
/// and `xournal-android/.../ink/LaserTest.kt`.
final class LaserTests: XCTestCase {
    func testKeepsATrailWhileDownAndDropsItFadeMsAfterTheLift() {
        let laser = Laser()
        laser.start(page: 2, x: 10, y: 10)
        laser.add(x: 20, y: 20)
        XCTAssertEqual(laser.prune(at: 0), Set([2]))
        XCTAssertTrue(laser.isActive)

        laser.end(at: 1000)
        XCTAssertEqual(laser.prune(at: 1000 + Laser.fadeMs - 1), Set([2]))
        XCTAssertTrue(laser.isActive)

        // The page is reported once more on the frame the trail goes, so the overlay is cleared.
        XCTAssertEqual(laser.prune(at: 1000 + Laser.fadeMs), Set([2]))
        XCTAssertFalse(laser.isActive)
        XCTAssertEqual(laser.prune(at: 1000 + Laser.fadeMs + 16), Set())
    }

    func testFadeMsIsTheWebs1500() {
        XCTAssertEqual(Laser.fadeMs, 1500.0)
    }

    func testAlphaIsFullWhileDownThenFallsLinearlyFromTheLift() {
        let laser = Laser()
        laser.start(page: 0, x: 1, y: 1)
        XCTAssertEqual(laser.trails[0].alpha(at: 99_999), 1.0)

        laser.end(at: 500)
        XCTAssertEqual(laser.trails[0].alpha(at: 500), 1.0, accuracy: 1e-12)
        XCTAssertEqual(laser.trails[0].alpha(at: 500 + 750), 0.5, accuracy: 1e-12)
        XCTAssertEqual(laser.trails[0].alpha(at: 500 + 1500), 0.0, accuracy: 1e-12)
        XCTAssertEqual(laser.trails[0].alpha(at: 10_000), 0.0)
    }

    func testNoPenDownTimeCountsTowardsTheFade() {
        let laser = Laser()
        laser.start(page: 0, x: 0, y: 0)
        laser.prune(at: 10_000)
        XCTAssertTrue(laser.isActive, "a trail held down for 10 s still shows")

        laser.end(at: 10_000)
        laser.prune(at: 10_000 + Laser.fadeMs - 1)
        XCTAssertTrue(laser.isActive)
        laser.prune(at: 10_000 + Laser.fadeMs)
        XCTAssertFalse(laser.isActive)
    }

    func testOverlappingTrailsFadeOnTheirOwnSchedules() {
        let laser = Laser()
        laser.start(page: 0, x: 0, y: 0)
        laser.add(x: 5, y: 5)
        laser.end(at: 0)

        laser.start(page: 0, x: 50, y: 50)
        laser.end(at: 1000)

        XCTAssertEqual(laser.trails.count, 2)
        XCTAssertEqual(laser.trails[0].alpha(at: 1000), 1.0 - 1000.0 / 1500.0, accuracy: 1e-12)
        XCTAssertEqual(laser.trails[1].alpha(at: 1000), 1.0, accuracy: 1e-12)

        laser.prune(at: 1500)
        XCTAssertEqual(laser.trails.count, 1, "the older trail goes first")
        XCTAssertEqual(laser.trails[0].end, 1000)

        laser.prune(at: 2500)
        XCTAssertFalse(laser.isActive)
    }

    func testAMoveAfterTheLiftIsIgnoredAndEndIsIdempotent() {
        let laser = Laser()
        laser.start(page: 1, x: 0, y: 0)
        laser.end(at: 100)
        laser.add(x: 9, y: 9)
        laser.end(at: 900)

        XCTAssertEqual(laser.trails.count, 1)
        XCTAssertEqual(laser.trails[0].points.count, 1)
        XCTAssertEqual(laser.trails[0].end, 100)
    }

    func testAddAndEndWithNoTrailDoNothing() {
        let laser = Laser()
        laser.add(x: 1, y: 1)
        laser.end(at: 1)
        XCTAssertFalse(laser.isActive)
        XCTAssertTrue(laser.prune(at: 100).isEmpty)
    }

    func testPointsPreserveOrderAcrossManySamples() {
        let laser = Laser()
        laser.start(page: 0, x: 0, y: 0)
        for i in 1..<500 {
            laser.add(x: Double(i), y: Double(i * 2))
        }
        XCTAssertEqual(laser.trails.count, 1)
        XCTAssertEqual(laser.trails[0].points.count, 500)
        for i in 0..<500 {
            XCTAssertEqual(laser.trails[0].points[i].x, Double(i))
            XCTAssertEqual(laser.trails[0].points[i].y, Double(i * 2))
        }
    }

    func testNonFinitePointsAreDropped() {
        let laser = Laser()
        laser.start(page: 0, x: .nan, y: 0)
        XCTAssertFalse(laser.isActive)
        laser.start(page: 0, x: 1, y: 1)
        laser.add(x: .infinity, y: 2)
        laser.add(x: 2, y: -.infinity)
        XCTAssertEqual(laser.trails.count, 1)
        XCTAssertEqual(laser.trails[0].points.count, 1)
    }

    func testOnPageCancelActiveAndClear() {
        let laser = Laser()
        laser.start(page: 3, x: 1, y: 1)
        laser.end(at: 100)
        laser.start(page: 4, x: 2, y: 2)
        XCTAssertTrue(laser.onPage(3))
        XCTAssertTrue(laser.onPage(4))
        XCTAssertFalse(laser.onPage(2))

        laser.cancelActive()
        XCTAssertTrue(laser.onPage(3))
        XCTAssertFalse(laser.onPage(4))

        laser.clear()
        XCTAssertFalse(laser.isActive)
        XCTAssertFalse(laser.onPage(3))
    }

    func testColorsAndWidthsMatchTheWeb() {
        XCTAssertEqual(Laser.coreColor, Rgba(r: 255, g: 43, b: 43, a: 255))
        XCTAssertEqual(Laser.glowColor, Rgba(r: 255, g: 60, b: 60, a: 89))
        XCTAssertEqual(Laser.glowAlpha, 0.35, accuracy: 1e-12)
        XCTAssertEqual(Laser.glowWidth, 9.0)
        XCTAssertEqual(Laser.coreWidth, 3.5)
    }
}
