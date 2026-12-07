import XCTest
@testable import XoppCore

/// SHP-10: the screen-anchored ruler.
final class RulerOverlayTests: XCTestCase {
    private let portrait = Box(minX: 0, minY: 76, maxX: 834, maxY: 1174)
    private let landscape = Box(minX: 0, minY: 76, maxX: 1194, maxY: 814)
    private let narrow = Box(minX: 0, minY: 76, maxX: 320, maxY: 814)

    private var level: ScreenRuler { ScreenRuler(cx: 400, cy: 500, angle: 0, length: 600) }

    private func degrees(_ value: Double) -> Double { value * .pi / 180 }

    func testLengthIsEightyPercentOfTheShortSideCappedAt720() {
        expectClose(screenRulerLength(viewWidth: 834, viewHeight: 1194), 667.2)
        expectClose(screenRulerLength(viewWidth: 1194, viewHeight: 834), 667.2)
        expectClose(screenRulerLength(viewWidth: 1032, viewHeight: 1376), 720)
        expectClose(screenRulerLength(viewWidth: 320, viewHeight: 834), 256)
    }

    func testPlacedLevelInTheMiddleOfTheUsableArea() {
        let ruler = ScreenRuler.placed(viewWidth: 834, viewHeight: 1194, usable: portrait)
        expectClose(ruler.cx, 417)
        expectClose(ruler.cy, 625)
        expectClose(ruler.angle, 0)
    }

    func testScreenModelIsCentredWhateverTheAngle() {
        var ruler = level
        ruler.angle = degrees(37)
        let middle = centre(ruler.screenModel)
        expectClose(middle.x, 400)
        expectClose(middle.y, 500)
        expectClose(ruler.screenModel.thickness, screenRulerThickness)
    }

    func testHitsBodyAndKnob() {
        XCTAssertEqual(level.hit(x: 200, y: 500), .body as RulerHit?)
        let knob = level.knobCentre
        XCTAssertEqual(level.hit(x: knob.x, y: knob.y), .rotate as RulerHit?)
        XCTAssertNil(level.hit(x: 400, y: 560))
    }

    func testMoveChangesOnlyThePosition() {
        let next = level.moved(dx: 30, dy: -40)
        expectClose(next.cx, 430)
        expectClose(next.cy, 460)
        expectClose(next.angle, 0)
        expectClose(next.length, 600)
    }

    func testTwoFingersMoveAndTurnAboutTheirMidpoint() {
        // Fingers 200 apart, centred on the ruler, turn 40° (no snap) and slide by (10, 20).
        let a0 = Pt(x: 300, y: 500)
        let b0 = Pt(x: 500, y: 500)
        let turn = degrees(40)
        let a1 = Pt(x: 410 - 100 * cos(turn), y: 520 - 100 * sin(turn))
        let b1 = Pt(x: 410 + 100 * cos(turn), y: 520 + 100 * sin(turn))
        let next = level.twoFingers(from: a0, b0, to: a1, b1)
        expectClose(next.angle, turn)
        expectClose(next.cx, 410)
        expectClose(next.cy, 520)
    }

    func testTwoFingersKeepThePointUnderTheMidpoint() {
        // The midpoint is 150 right of the centre: after a quarter turn the centre is 150 above it.
        let a0 = Pt(x: 500, y: 500)
        let b0 = Pt(x: 600, y: 500)
        let next = level.twoFingers(from: a0, b0, to: Pt(x: 550, y: 450), Pt(x: 550, y: 550))
        expectClose(next.angle, .pi / 2)
        expectClose(next.cx, 550)
        expectClose(next.cy, 350)
    }

    func testTwoFingersSnapToFifteenDegreesWithinThree() {
        let a0 = Pt(x: 300, y: 500)
        let b0 = Pt(x: 500, y: 500)
        func turned(_ value: Double) -> ScreenRuler {
            let t = degrees(value)
            return level.twoFingers(from: a0, b0, to: a0, Pt(x: 300 + 200 * cos(t), y: 500 + 200 * sin(t)))
        }
        expectClose(turned(28).angle, degrees(30))
        expectClose(turned(24).angle, degrees(24))
        expectClose(turned(2).angle, 0)
    }

    func testAPureTwoFingerDragDoesNotSnapAnOddAngle() {
        var ruler = level
        ruler.angle = degrees(16)
        let next = ruler.twoFingers(from: Pt(x: 300, y: 500), Pt(x: 500, y: 500), to: Pt(x: 310, y: 500), Pt(x: 510, y: 500))
        expectClose(next.angle, degrees(16))
        expectClose(next.cx, 410)
    }

    func testKnobTurnsAboutTheCentre() {
        let next = level.knobTurn(from: Pt(x: 600, y: 500), to: Pt(x: 400 + 200 * cos(degrees(44)), y: 500 + 200 * sin(degrees(44))))
        expectClose(next.angle, degrees(45))
        expectClose(next.cx, 400)
        expectClose(next.cy, 500)
    }

    func testClampKeepsAThirdOfTheBodyOnScreenAtAnyAngle() {
        for value in stride(from: -180.0, through: 180.0, by: 15) {
            for corner in [Pt(x: -900, y: -900), Pt(x: 5000, y: -900), Pt(x: -900, y: 5000), Pt(x: 5000, y: 5000)] {
                let ruler = ScreenRuler(cx: corner.x, cy: corner.y, angle: degrees(value), length: 600).clamped(to: portrait)
                XCTAssertTrue(ruler.cx >= portrait.minX && ruler.cx <= portrait.maxX)
                XCTAssertTrue(ruler.cy >= portrait.minY && ruler.cy <= portrait.maxY)
                var visible = 0
                let model = ruler.screenModel
                for step in 0...600 {
                    let point = toPage(model, Double(step), screenRulerThickness / 2)
                    if point.x >= portrait.minX - 0.001, point.x <= portrait.maxX + 0.001,
                       point.y >= portrait.minY - 0.001, point.y <= portrait.maxY + 0.001 {
                        visible += 1
                    }
                }
                XCTAssertGreaterThanOrEqual(visible, 200, "angle \(value)")
            }
        }
    }

    func testClampLeavesARulerThatIsAlreadyInsideAlone() {
        XCTAssertEqual(level.clamped(to: portrait), level)
    }

    func testRotatingTheDeviceKeepsTheRelativePlaceAndComesBack() {
        let start = ScreenRuler(cx: 300, cy: 600, angle: degrees(30), length: screenRulerLength(viewWidth: 834, viewHeight: 1194))
        let turned = start.resized(fromWidth: 834, fromHeight: 1194, toWidth: 1194, toHeight: 834, usable: landscape)
        expectClose(turned.cx / 1194, 300.0 / 834)
        expectClose(turned.cy / 834, 600.0 / 1194)
        expectClose(turned.length, start.length)
        let back = turned.resized(fromWidth: 1194, fromHeight: 834, toWidth: 834, toHeight: 1194, usable: portrait)
        expectClose(back.cx, 300)
        expectClose(back.cy, 600)
        expectClose(back.angle, start.angle)
    }

    func testSplitViewShortensAndBackRestoresTheLength() {
        let full = screenRulerLength(viewWidth: 1194, viewHeight: 834)
        let start = ScreenRuler(cx: 900, cy: 400, angle: 0, length: full)
        let split = start.resized(fromWidth: 1194, fromHeight: 834, toWidth: 320, toHeight: 834, usable: narrow)
        expectClose(split.length, 256)
        XCTAssertTrue(split.cx >= 256.0 / 6 && split.cx <= 320 - 256.0 / 6)
        expectClose(split.cy, 400)
        let back = split.resized(fromWidth: 320, fromHeight: 834, toWidth: 1194, toHeight: 834, usable: landscape)
        expectClose(back.length, full)
        expectClose(back.cx, 900)
        expectClose(back.cy, 400)
    }

    func testPageConversionAtSeveralZoomsAndScrollOffsets() {
        var ruler = level
        ruler.angle = degrees(30)
        let top = toPage(ruler.screenModel, 100, 0)
        for zoom in [0.5, 1.0, 2.0, 4.0] {
            for offset in [Pt(x: 0, y: 0), Pt(x: 137, y: 905)] {
                let origin = Pt(x: 20 * zoom - offset.x, y: 40 * zoom - offset.y)
                let page = ruler.pageRuler(zoom: zoom, pageOriginOnScreen: origin, page: 3)
                XCTAssertEqual(page.page, 3)
                expectClose(page.length, 600 / zoom)
                expectClose(page.thickness, screenRulerThickness / zoom)
                expectClose(page.angle, ruler.angle)
                // The same spot on the ruler is the same spot on screen after the round trip.
                let point = toPage(page, 100 / zoom, 0)
                expectClose(point.x * zoom + origin.x, top.x)
                expectClose(point.y * zoom + origin.y, top.y)
            }
        }
    }

    func testEdgeLockAfterZoomUsesFourteenScreenPoints() {
        for zoom in [0.5, 1.0, 3.0] {
            let origin = Pt(x: 0, y: -120)
            let page = level.pageRuler(zoom: zoom, pageOriginOnScreen: origin, page: 0)
            // Top edge on screen is y = 464.
            func side(screenY: Double, pencil: Bool = true) -> Int? {
                rulerStrokeSide(page, 200 / zoom, (screenY - origin.y) / zoom, zoom: zoom, onBodyLocks: pencil)
            }
            XCTAssertEqual(side(screenY: 464 - 13), -1 as Int?)
            XCTAssertNil(side(screenY: 464 - 16))
            XCTAssertEqual(side(screenY: 536 + 13), 1 as Int?)
            XCTAssertNil(side(screenY: 536 + 16))
            // The locked line runs along the edge, half a pen width outside it.
            let a = edgePoint(page, 10, -1, 2)
            expectClose(a.y * zoom + origin.y, 464 - zoom)
        }
    }

    func testPencilOnTheBodyTakesTheNearerEdgeAndAFingerDoesNot() {
        let page = level.pageRuler(zoom: 1, pageOriginOnScreen: Pt(x: 0, y: 0), page: 0)
        XCTAssertEqual(rulerStrokeSide(page, 200, 470, zoom: 1, onBodyLocks: true), -1 as Int?)
        XCTAssertEqual(rulerStrokeSide(page, 200, 530, zoom: 1, onBodyLocks: true), 1 as Int?)
        XCTAssertNil(rulerStrokeSide(page, 200, 530, zoom: 1, onBodyLocks: false))
    }

    func testTicksAreOnePageCentimetreAndThinOut() {
        expectClose(rulerTicks(zoom: 1).pointsPerCm, ptPerCm)
        XCTAssertEqual(rulerTicks(zoom: 2).perCm, 10)
        XCTAssertEqual(rulerTicks(zoom: 2).labelEvery, 1)
        XCTAssertEqual(rulerTicks(zoom: 0.5).perCm, 2)
        XCTAssertEqual(rulerTicks(zoom: 0.5).labelEvery, 2)
        XCTAssertEqual(rulerTicks(zoom: 0.2).labelEvery, 5)
        expectClose(rulerTicks(zoom: 4).pointsPerCm, 4 * ptPerCm)
    }
}
