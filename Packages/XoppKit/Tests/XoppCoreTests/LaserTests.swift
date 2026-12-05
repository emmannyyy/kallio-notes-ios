import XCTest
@testable import XoppCore

/// Port of `xournal-web/src/ink/smallTools.test.ts` (`describe("laser")`)
/// and `xournal-android/.../ink/LaserTest.kt`.
/// TLS-01 (`kallio-qa/specs/laser-session.md`): one writing session, 1.2 s grace, 0.5 s shared fade.
final class LaserTests: XCTestCase {
    private let grace = Laser.graceMs
    private let fade = Laser.fadeMs

    /// Draws one stroke from `down` to `up` (ms) on `page`.
    private func stroke(_ laser: Laser, page: Int = 0, down: Double, up: Double, x: Double = 0) {
        laser.start(page: page, x: x, y: 0)
        laser.add(x: x + 5, y: 5)
        laser.prune(at: down)
        laser.end(at: up)
    }

    func testTLS01ConstantsAreGrace1200AndFade500() {
        XCTAssertEqual(Laser.graceMs, 1200.0)
        XCTAssertEqual(Laser.fadeMs, 500.0)
        XCTAssertEqual(Laser.lifetimeMs, 1700.0)
    }

    func testTLS01ContinuousWritingKeepsTheFirstStrokeAtFullOpacity() {
        // 5 strokes over 3.6 s, 700 ms pen-up gaps (< graceMs).
        let laser = Laser()
        var t = 0.0
        for i in 0..<5 {
            laser.prune(at: t)
            stroke(laser, down: t, up: t + 200, x: Double(i * 20))
            t += 200
            // Every frame inside the gap still shows every stroke at full opacity.
            for dt in stride(from: 0.0, through: 700, by: 50) {
                laser.prune(at: t + dt)
                XCTAssertEqual(laser.trails.count, i + 1)
                XCTAssertEqual(laser.alpha(at: t + dt), 1.0)
            }
            t += 700
        }
        XCTAssertGreaterThanOrEqual(t, 3000)
        XCTAssertEqual(laser.trails.count, 5, "the first stroke is still there after 3 s of writing")
        XCTAssertEqual(laser.trails[0].points.first, Pt(x: 0, y: 0))
        XCTAssertEqual(laser.alpha(at: t), 1.0)
    }

    func testTLS01HeldPenKeepsEverythingVisible() {
        let laser = Laser()
        stroke(laser, down: 0, up: 300)
        stroke(laser, down: 800, up: 1100, x: 20)
        laser.start(page: 0, x: 50, y: 50) // pen down at 1500 and held still
        for now in stride(from: 1500.0, through: 1500 + 10_000, by: 250) {
            laser.prune(at: now)
            XCTAssertEqual(laser.trails.count, 3)
            XCTAssertEqual(laser.alpha(at: now), 1.0)
            XCTAssertFalse(laser.isFading(at: now))
        }
        XCTAssertNil(laser.lastUp, "no clock runs while a trail is down")

        laser.end(at: 11_500)
        laser.prune(at: 11_500 + grace + fade - 1)
        XCTAssertEqual(laser.trails.count, 3)
        laser.prune(at: 11_500 + grace + fade)
        XCTAssertFalse(laser.isActive)
    }

    func testTLS01AllStrokesFadeTogetherAfterTheGracePeriod() {
        let laser = Laser()
        stroke(laser, page: 0, down: 0, up: 200)
        stroke(laser, page: 1, down: 600, up: 900, x: 30)
        stroke(laser, page: 0, down: 1500, up: 2000, x: 60)
        let up = 2000.0

        XCTAssertEqual(laser.alpha(at: up + grace - 100), 1.0)
        XCTAssertEqual(laser.alpha(at: up + grace), 1.0)
        XCTAssertFalse(laser.isFading(at: up + grace))

        let mid = up + grace + fade / 2
        laser.prune(at: mid)
        XCTAssertEqual(laser.trails.count, 3, "no stroke leaves before the others")
        XCTAssertTrue(laser.isFading(at: mid))
        XCTAssertEqual(laser.alpha(at: mid), 0.5, accuracy: 1e-12)

        XCTAssertEqual(laser.alpha(at: up + grace + fade * 0.2), 0.8, accuracy: 1e-12)
        XCTAssertEqual(laser.alpha(at: up + grace + fade), 0.0, accuracy: 1e-12)

        XCTAssertEqual(laser.prune(at: up + grace + fade - 1), Set([0, 1]))
        XCTAssertTrue(laser.isActive)
        // The pages are reported once more on the frame the session goes, so the overlay is cleared.
        XCTAssertEqual(laser.prune(at: up + grace + fade + 100), Set([0, 1]))
        XCTAssertFalse(laser.isActive)
        XCTAssertNil(laser.lastUp)
        XCTAssertEqual(laser.alpha(at: up + grace + fade + 100), 0)
        XCTAssertEqual(laser.prune(at: up + grace + fade + 200), Set())
    }

    func testTLS01PenDownDuringTheGracePeriodContinuesTheSession() {
        let laser = Laser()
        stroke(laser, down: 0, up: 100)
        laser.prune(at: 100 + grace - 1)
        laser.start(page: 0, x: 9, y: 9)
        XCTAssertNil(laser.lastUp)
        laser.prune(at: 100 + grace + fade + 500)
        XCTAssertEqual(laser.trails.count, 2)
        XCTAssertEqual(laser.alpha(at: 100 + grace + fade + 500), 1.0)
    }

    func testTLS01PenDownDuringTheFadeRestoresFullOpacity() {
        let laser = Laser()
        stroke(laser, down: 0, up: 100)
        stroke(laser, down: 400, up: 600, x: 20)
        let duringFade = 600 + grace + fade * 0.6
        laser.prune(at: duringFade)
        XCTAssertEqual(laser.alpha(at: duringFade), 0.4, accuracy: 1e-12)

        laser.start(page: 0, x: 40, y: 0)
        laser.prune(at: duringFade)
        XCTAssertEqual(laser.trails.count, 3, "the fading strokes belong to the continued session")
        XCTAssertEqual(laser.alpha(at: duringFade), 1.0)
        XCTAssertEqual(laser.alpha(at: duringFade + 5000), 1.0)

        laser.end(at: duringFade + 300)
        XCTAssertEqual(laser.alpha(at: duringFade + 300 + grace), 1.0)
        laser.prune(at: duringFade + 300 + grace + fade)
        XCTAssertFalse(laser.isActive)
    }

    func testTLS01PenDownAfterTheSessionIsGoneStartsANewOne() {
        let laser = Laser()
        stroke(laser, down: 0, up: 100)
        laser.prune(at: 100 + grace + fade)
        XCTAssertFalse(laser.isActive)
        laser.start(page: 0, x: 1, y: 1)
        XCTAssertEqual(laser.trails.count, 1)
    }

    func testTLS01CancelDropsOnlyThatStrokeAndStartsTheGraceNow() {
        let laser = Laser()
        stroke(laser, down: 0, up: 100)
        laser.start(page: 0, x: 30, y: 30)
        laser.prune(at: 5000) // held for a long time, then a pinch cancels it
        laser.cancelActive(at: 5000)
        XCTAssertEqual(laser.trails.count, 1)
        XCTAssertEqual(laser.lastUp, 5000)
        XCTAssertEqual(laser.alpha(at: 5000 + grace), 1.0)
        laser.prune(at: 5000 + grace + fade - 1)
        XCTAssertTrue(laser.isActive)
        laser.prune(at: 5000 + grace + fade)
        XCTAssertFalse(laser.isActive)

        // Cancelling the only stroke leaves no session at all.
        laser.start(page: 0, x: 1, y: 1)
        laser.cancelActive(at: 9000)
        XCTAssertFalse(laser.isActive)
        XCTAssertNil(laser.lastUp)
    }

    func testTLS01ClearDropsTheSessionAtOnce() {
        let laser = Laser()
        stroke(laser, down: 0, up: 100)
        laser.start(page: 2, x: 1, y: 1)
        laser.clear()
        XCTAssertFalse(laser.isActive)
        XCTAssertNil(laser.lastUp)
        XCTAssertEqual(laser.alpha(at: 200), 0)
    }

    func testTLS01SessionIsGlobalAcrossPages() {
        let laser = Laser()
        stroke(laser, page: 0, down: 0, up: 100)
        laser.prune(at: 100 + grace + fade / 2)
        stroke(laser, page: 3, down: 100 + grace + fade / 2, up: 3000)
        laser.prune(at: 3000 + grace)
        XCTAssertTrue(laser.onPage(0), "a stroke on page 4 keeps page 1's stroke alive")
        XCTAssertTrue(laser.onPage(3))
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
        XCTAssertEqual(laser.lastUp, 100)
    }

    func testAddAndEndWithNoTrailDoNothing() {
        let laser = Laser()
        laser.add(x: 1, y: 1)
        laser.end(at: 1)
        laser.cancelActive(at: 1)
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

    func testNonFinitePointsAndTimesAreDropped() {
        let laser = Laser()
        laser.start(page: 0, x: .nan, y: 0)
        XCTAssertFalse(laser.isActive)
        laser.start(page: 0, x: 1, y: 1)
        laser.add(x: .infinity, y: 2)
        laser.add(x: 2, y: -.infinity)
        XCTAssertEqual(laser.trails.count, 1)
        XCTAssertEqual(laser.trails[0].points.count, 1)
        laser.end(at: .nan)
        XCTAssertTrue(laser.isDown)
        XCTAssertEqual(laser.prune(at: .infinity), Set([0]))
        XCTAssertTrue(laser.isActive)
    }

    func testOnPageCancelActiveAndClear() {
        let laser = Laser()
        laser.start(page: 3, x: 1, y: 1)
        laser.end(at: 100)
        laser.start(page: 4, x: 2, y: 2)
        XCTAssertTrue(laser.onPage(3))
        XCTAssertTrue(laser.onPage(4))
        XCTAssertFalse(laser.onPage(2))

        laser.cancelActive(at: 200)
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
