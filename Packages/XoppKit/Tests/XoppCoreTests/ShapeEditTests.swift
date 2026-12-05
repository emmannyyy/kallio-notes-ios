import XCTest
@testable import XoppCore

/// Port of the web reference `src/ink/shapeEdit.test.ts` (SHP-12..17), one test per web case.
/// Contract: kallio-qa `specs/shape-edit-handles.md`.
final class ShapeEditTests: XCTestCase {
    private let black = Rgba(r: 0, g: 0, b: 0)
    private let free = ShapeDragOptions(zoom: 1, snap: false)

    private func stroke(_ points: [Pt], _ kshape: String? = nil, pressure: Bool = false) -> Stroke {
        Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: points.enumerated().map { i, p in
                StrokePoint(x: p.x, y: p.y, z: pressure && i < points.count - 1 ? 1.5 : -1)
            },
            kshape: kshape
        )
    }

    private func near(_ a: Pt, _ b: Pt, digits: Int = 6, file: StaticString = #filePath, line: UInt = #line) {
        expectClose(a.x, b.x, digits: digits, file: file, line: line)
        expectClose(a.y, b.y, digits: digits, file: file, line: line)
    }

    private func near(_ h: ShapeHandle, _ b: ShapeHandle, digits: Int, file: StaticString = #filePath, line: UInt = #line) {
        near(Pt(x: h.x, y: h.y), Pt(x: b.x, y: b.y), digits: digits, file: file, line: line)
    }

    /// Xournal++ desktop ArrowHandler order: S, (S,s1,S,s2,)… T, w1, T, w2, T.
    private func desktopArrow(_ s: Pt, _ t: Pt, double: Bool) -> [Pt] {
        let dist = 14.0
        let delta = Double.pi / 6
        let angle = atan2(t.y - s.y, t.x - s.x)
        var out = [s]
        if double {
            out += [Pt(x: s.x + dist * cos(angle + delta), y: s.y + dist * sin(angle + delta)), s]
            out += [Pt(x: s.x + dist * cos(angle - delta), y: s.y + dist * sin(angle - delta)), s]
        }
        out += [t, Pt(x: t.x - dist * cos(angle + delta), y: t.y - dist * sin(angle + delta)), t]
        out += [Pt(x: t.x - dist * cos(angle - delta), y: t.y - dist * sin(angle - delta)), t]
        return out
    }

    /// Xournal++ desktop EllipseHandler sampler (non-uniform parameter angle, 4-fold mirrored).
    private func desktopEllipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> [Pt] {
        let per = Int((5 + 0.3 * (abs(rx) + abs(ry))).rounded(.up))
        let step = Double.pi / 2 / Double(per)
        var shape = [Pt(x: cx + rx, y: cy)]
        for j in 1..<per {
            let tgt = step * Double(j)
            let a = 0.25 * atan2(abs(ry) * sin(tgt), abs(rx) * cos(tgt)) + 0.75 * tgt
            shape.append(Pt(x: cx + rx * cos(a), y: cy + ry * sin(a)))
        }
        shape.append(Pt(x: cx, y: cy + ry))
        let q2 = shape.dropLast().reversed().map { Pt(x: 2 * cx - $0.x, y: $0.y) }
        shape += q2
        let half = shape.dropLast().reversed().map { Pt(x: $0.x, y: 2 * cy - $0.y) }
        shape += half
        return shape
    }

    private func ellipseOf(_ shape: EditableShape?, file: StaticString = #filePath, line: UInt = #line) -> EllipseShape? {
        guard case .ellipse(let e)? = shape else {
            XCTFail("not an ellipse: \(String(describing: shape))", file: file, line: line)
            return nil
        }
        return e
    }

    private func arrowOf(_ shape: EditableShape?, file: StaticString = #filePath, line: UInt = #line) -> ArrowShape? {
        guard case .arrow(let a)? = shape else {
            XCTFail("not an arrow: \(String(describing: shape))", file: file, line: line)
            return nil
        }
        return a
    }

    // MARK: - Detection without a hint (§1.2)

    func testFindsATwoPointLine() {
        XCTAssertEqual(readShape(stroke([Pt(x: 0, y: 0), Pt(x: 50, y: 10)]))?.kind, .line)
    }

    func testFindsWebOrderAndDesktopOrderArrowsAndDoubleArrows() throws {
        let a = Pt(x: 10, y: 20)
        let b = Pt(x: 210, y: 70)
        let cases: [(EditableShape?, KShape)] = [
            (detectShape(shapePath(.arrow, a, b, 2)), .arrow),
            (detectShape(shapePath(.doubleArrow, a, b, 2)), .darrow),
            (detectShape(desktopArrow(a, b, double: false)), .arrow),
            (detectShape(desktopArrow(a, b, double: true)), .darrow),
        ]
        for (shape, kind) in cases {
            XCTAssertEqual(shape?.kind, kind)
            let arrow = try XCTUnwrap(arrowOf(shape))
            near(arrow.tail, a)
            near(arrow.tip, b)
        }
        let desk = try XCTUnwrap(arrowOf(detectShape(desktopArrow(a, b, double: false))))
        expectClose(desk.head, 14, digits: 6)
        expectClose(desk.alpha, Double.pi / 6, digits: 6)
    }

    func testFindsAFivePointRectangleAndAClosedTriangleAsPolygons() {
        let rect = detectShape(shapePath(.rect, Pt(x: 0, y: 0), Pt(x: 100, y: 60), 2))
        guard case .poly(let points, let closed)? = rect else { return XCTFail("rect") }
        XCTAssertTrue(closed)
        XCTAssertEqual(points.count, 5)
        let tri = detectShape([Pt(x: 0, y: 0), Pt(x: 100, y: 0), Pt(x: 40, y: 70), Pt(x: 0, y: 0)])
        guard case .poly(_, let triClosed)? = tri else { return XCTFail("triangle") }
        XCTAssertTrue(triClosed)
    }

    func testAResizedArrowWithoutAHintIsNotReadAsAPolyline() {
        let squashed = shapePath(.arrow, Pt(x: 0, y: 0), Pt(x: 100, y: 60), 2).map { Pt(x: $0.x * 2.5, y: $0.y * 0.4) }
        XCTAssertNotEqual(detectShape(squashed)?.kind, .poly)
    }

    func testNeverDetectsAnOpenPolylineWithoutAHint() {
        XCTAssertNil(detectShape([Pt(x: 0, y: 0), Pt(x: 30, y: 10), Pt(x: 60, y: 0)]))
        // a 13-point quick mouse stroke (no pressure), as in web e2e/lasso.pw.ts
        let mouse = (0..<13).map { i in Pt(x: Double(i) * 10, y: 20 * sin(Double(i) / 2)) }
        XCTAssertNil(detectShape(mouse))
        XCTAssertNil(detectShape(axesPath(Pt(x: 0, y: 0), Pt(x: 200, y: 150), 2)))
    }

    func testAHintedOpenPolylineIsEditableWhenItsPointsAreDistinct() {
        let pts = [Pt(x: 0, y: 0), Pt(x: 30, y: 10), Pt(x: 60, y: 0)]
        guard case .poly(_, let closed)? = readShape(stroke(pts, "poly")) else { return XCTFail("poly") }
        XCTAssertFalse(closed)
        XCTAssertNotEqual(readShape(stroke(pts + [Pt(x: 30, y: 10)], "poly"))?.kind, .poly)
    }

    func testRejectsSparseFreehandLoopsShortEdgesOrShallowCorners() {
        // the vertex at (40, 2) turns by only ~6°
        let loop = [Pt(x: 0, y: 0), Pt(x: 40, y: 2), Pt(x: 80, y: 0), Pt(x: 80, y: 60), Pt(x: 0, y: 60), Pt(x: 0, y: 0)]
        XCTAssertNil(detectShape(loop))
        // edges shorter than 8 pt are rejected
        XCTAssertNil(detectShape([Pt(x: 0, y: 0), Pt(x: 6, y: 0), Pt(x: 3, y: 5), Pt(x: 0, y: 0)]))
    }

    func testFindsA72SegmentEllipseAndADesktopSampledEllipse() throws {
        let web = try XCTUnwrap(ellipseOf(detectShape(shapePath(.ellipse, Pt(x: 0, y: 0), Pt(x: 200, y: 100), 2))))
        XCTAssertEqual(web.count, 72)
        expectClose(web.fit.rx, 100, digits: 6)
        expectClose(web.fit.ry, 50, digits: 6)
        let desk = try XCTUnwrap(ellipseOf(detectShape(desktopEllipse(300, 200, 120, 45))))
        expectClose(desk.fit.cx, 300, digits: 6)
        expectClose(desk.fit.cy, 200, digits: 6)
        expectClose(desk.fit.rx, 120, digits: 4)
        expectClose(desk.fit.ry, 45, digits: 4)
        XCTAssertEqual(detectShape(desktopEllipse(50, 50, 30, 30))?.kind, .ellipse)
    }

    func testReadsACurveOnlyWithItsHintAndAStraightOddCountStrokeIsNeverACurve() {
        let pts = curvePoints(Pt(x: 0, y: 0), Pt(x: 60, y: -40), Pt(x: 140, y: 0))
        XCTAssertNil(detectShape(pts))
        XCTAssertEqual(readShape(stroke(pts, "curve"))?.kind, .curve)
        let straight = (0..<13).map { i in Pt(x: Double(i) * 140 / 12, y: Double(i) * 20 / 12) }
        XCTAssertNil(detectShape(straight))
    }

    func testRejectsPressureStrokesAndFreehandInk() {
        XCTAssertNil(readShape(stroke([Pt(x: 0, y: 0), Pt(x: 50, y: 10)], pressure: true)))
        XCTAssertNil(readShape(stroke(shapePath(.rect, Pt(x: 0, y: 0), Pt(x: 100, y: 60), 2), "poly", pressure: true)))
        let wobbly = (0..<40).map { i in Pt(x: Double(i) * 5, y: sin(Double(i) * 0.9) * 6) }
        XCTAssertNil(readShape(stroke(wobbly)))
    }

    func testUsesAValidHintAndIgnoresUnknownOrUnfittingHints() {
        let tri = [Pt(x: 0, y: 0), Pt(x: 100, y: 0), Pt(x: 40, y: 70), Pt(x: 0, y: 0)]
        XCTAssertEqual(readShape(stroke(tri, "poly"))?.kind, .poly)
        XCTAssertEqual(readShape(stroke(tri, "banana"))?.kind, .poly)
        // A "line" hint on 4 points does not fit: detection takes over.
        XCTAssertEqual(readShape(stroke(tri, "line"))?.kind, .poly)
    }

    // MARK: - Polygon vertex drags (§3.1)

    private let tri = [Pt(x: 100, y: 100), Pt(x: 200, y: 100), Pt(x: 150, y: 180), Pt(x: 100, y: 100)]

    func testMovesOnlyTheDraggedVertexAndTheClosingPointFollowsTheFirst() throws {
        let shape = try XCTUnwrap(readShape(stroke(tri, "poly")))
        XCTAssertEqual(shapeHandles(shape).count, 3)
        let moved = shapePoints(dragHandle(shape, 2, to: Pt(x: 190, y: 210), free))
        XCTAssertEqual(moved, [tri[0], tri[1], Pt(x: 190, y: 210), tri[3]])
        let first = shapePoints(dragHandle(shape, 0, to: Pt(x: 140, y: 130), free))
        XCTAssertEqual(first, [Pt(x: 140, y: 130), tri[1], tri[2], Pt(x: 140, y: 130)])
    }

    func testTurnsARectangleIntoATrapezium() throws {
        let rect = try XCTUnwrap(readShape(stroke(shapePath(.rect, Pt(x: 0, y: 0), Pt(x: 100, y: 60), 2))))
        let pts = shapePoints(dragHandle(rect, 1, to: Pt(x: 80, y: 0), free))
        XCTAssertEqual(pts, [Pt(x: 0, y: 0), Pt(x: 80, y: 0), Pt(x: 100, y: 60), Pt(x: 0, y: 60), Pt(x: 0, y: 0)])
    }

    func testKeepsAClosedPolygonsStoredPointsExactlyApartFromTheDraggedVertex() throws {
        let rough = [Pt(x: 0.123, y: 0.456), Pt(x: 100.5, y: 0.25), Pt(x: 50.75, y: 80.125), Pt(x: 0.3, y: 0.2)]
        let shape = try XCTUnwrap(readShape(stroke(rough, "poly")))
        let pts = shapePoints(dragHandle(shape, 1, to: Pt(x: 120, y: 10), free))
        XCTAssertEqual(pts, [rough[0], Pt(x: 120, y: 10), rough[2], rough[3]])
    }

    // MARK: - Ellipses (§3.3)

    private let e = ShapeEllipseFit(cx: 200, cy: 150, rx: 80, ry: 40, theta: 0.5)

    func testTheConicFitIsExactForSamplesThatAreNotUniformInAngle() throws {
        // Angles clustered near the axes, mirrored in every quadrant, then rotated by 0.7.
        let quarter: [Double] = [0, 0.03, 0.08, 0.15, 0.4, 0.9, 1.3, 1.45, 1.52, 1.555]
        var angles: [Double] = []
        for q in 0..<4 {
            for a in quarter {
                let local: Double = q % 2 == 0 ? a : Double.pi / 2 - a
                angles.append(local + Double(q) * Double.pi / 2)
            }
        }
        let c7: Double = cos(0.7)
        let s7: Double = sin(0.7)
        let pts = angles.map { (t: Double) -> Pt in
            let u: Double = 120 * cos(t)
            let v: Double = 45 * sin(t)
            return Pt(x: 300 + u * c7 - v * s7, y: 200 + u * s7 + v * c7)
        }
        let fit = try XCTUnwrap(fitEllipse(pts))
        expectClose(fit.cx, 300, digits: 9)
        expectClose(fit.cy, 200, digits: 9)
        expectClose(fit.rx, 120, digits: 9)
        expectClose(fit.ry, 45, digits: 9)
        expectClose(fit.theta, 0.7, digits: 9)
        XCTAssertLessThan(ellipseResidual(pts, fit), 1e-9)
        // The covariance shortcut would be off by several percent here.
        var sxx = 0.0
        for p in pts {
            let u: Double = (p.x - 300) * c7 + (p.y - 200) * s7
            sxx += u * u
        }
        let pcaRx: Double = (2 * sxx / Double(pts.count)).squareRoot()
        XCTAssertGreaterThan(Swift.abs(pcaRx - 120) / 120, 0.02)
        XCTAssertEqual(detectShape(pts + [pts[0]])?.kind, .ellipse)
    }

    func testTheConicFitRecoversARotatedUniformEllipseExactly() throws {
        let pts = Array(ellipsePoints(e, count: 72).dropLast())
        let fit = try XCTUnwrap(fitEllipse(pts))
        expectClose(fit.cx, 200, digits: 9)
        expectClose(fit.cy, 150, digits: 9)
        expectClose(fit.rx, 80, digits: 9)
        expectClose(fit.ry, 40, digits: 9)
        expectClose(fit.theta, 0.5, digits: 9)
        XCTAssertLessThan(ellipseResidual(pts, fit), 1e-9)
    }

    func testAnAxisDragMovesThatSideAndTheOppositeHandleTheOtherAxisAndThetaStay() throws {
        let shape = try XCTUnwrap(readShape(stroke(ellipsePoints(e, count: 72), "ellipse")))
        let handles = shapeHandles(shape)
        let opposite = handles[1]
        // Drag the +e1 handle 30 pt further out along e1.
        let to = Pt(x: handles[0].x + 30 * cos(0.5), y: handles[0].y + 30 * sin(0.5))
        let next = dragHandle(shape, 0, to: to, free)
        let ell = try XCTUnwrap(ellipseOf(next))
        expectClose(ell.fit.rx, 95, digits: 9)
        expectClose(ell.fit.ry, 40, digits: 9)
        expectClose(ell.fit.theta, 0.5, digits: 9)
        near(shapeHandles(next)[1], opposite, digits: 9)
        // Same point count as before; regenerated points stay on the new ellipse.
        XCTAssertEqual(shapePoints(next).count, 73)
        XCTAssertEqual(detectShape(shapePoints(next))?.kind, .ellipse)
    }

    func testClampsPastTheCentreToAOnePointSemiAxis() throws {
        let shape = try XCTUnwrap(readShape(stroke(ellipsePoints(e, count: 72), "ellipse")))
        let far = shapeHandles(shape)[1]
        let next = try XCTUnwrap(ellipseOf(dragHandle(shape, 0, to: Pt(x: far.x - 50, y: far.y), free)))
        XCTAssertEqual(next.fit.rx, 1)
    }

    func testSnapsToACircleWithinFourPercent() throws {
        let shape = try XCTUnwrap(readShape(stroke(ellipsePoints(ShapeEllipseFit(cx: 0, cy: 0, rx: 80, ry: 50, theta: 0), count: 72), "ellipse")))
        let minus = shapeHandles(shape)[3] // (0, -50): fixed when dragging handle 2
        // drag so the new ry is 78.5 (within 4 % of 80).
        let snapped = try XCTUnwrap(ellipseOf(dragHandle(shape, 2, to: Pt(x: 0, y: minus.y + 157), ShapeDragOptions(zoom: 1))))
        XCTAssertEqual(snapped.fit.ry, 80)
        let unsnapped = try XCTUnwrap(ellipseOf(dragHandle(shape, 2, to: Pt(x: 0, y: minus.y + 157), free)))
        expectClose(unsnapped.fit.ry, 78.5, digits: 9)
    }

    // MARK: - Arrows (§3.2)

    func testAnEndpointDragRegeneratesTheHeadWithTheSameLengthAndAngle() throws {
        for pts in [shapePath(.arrow, Pt(x: 0, y: 0), Pt(x: 200, y: 0), 2), desktopArrow(Pt(x: 0, y: 0), Pt(x: 200, y: 0), double: false)] {
            let shape = try XCTUnwrap(readShape(stroke(pts)))
            let arrow = try XCTUnwrap(arrowOf(shape))
            XCTAssertFalse(arrow.double)
            let next = dragHandle(shape, 1, to: Pt(x: 100, y: 120), free)
            let moved = try XCTUnwrap(arrowOf(next))
            XCTAssertEqual(moved.head, arrow.head)
            let out = shapePoints(next)
            // Mobile/web order: tail, tip, wing, tip, wing.
            XCTAssertEqual(out.count, 5)
            near(out[1], Pt(x: 100, y: 120))
            expectClose(hypot(out[2].x - 100, out[2].y - 120), arrow.head, digits: 9)
            expectClose(hypot(out[4].x - 100, out[4].y - 120), arrow.head, digits: 9)
            let again = try XCTUnwrap(arrowOf(detectShape(out)))
            expectClose(again.alpha, arrow.alpha, digits: 9)
        }
    }

    func testADoubleArrowKeepsBothHeads() throws {
        let shape = try XCTUnwrap(readShape(stroke(desktopArrow(Pt(x: 0, y: 0), Pt(x: 200, y: 0), double: true))))
        let out = shapePoints(dragHandle(shape, 0, to: Pt(x: -50, y: 0), free))
        XCTAssertEqual(out.count, 8)
        XCTAssertEqual(detectShape(out)?.kind, .darrow)
    }

    // MARK: - Lines and curves (§3.4)

    private let line = EditableShape.line(a: Pt(x: 0, y: 0), b: Pt(x: 200, y: 0))

    func testBendingALineGivesAnOddNWhoseMiddleSampleIsMWithControlPoint() throws {
        let mid = Pt(x: 100, y: -60)
        let bent = dragHandle(line, 2, to: mid, free)
        XCTAssertEqual(bent.kind, .curve)
        let pts = shapePoints(bent)
        XCTAssertEqual(pts.count % 2, 1)
        XCTAssertGreaterThanOrEqual(pts.count, 17)
        XCTAssertLessThanOrEqual(pts.count, 129)
        XCTAssertEqual(pts[(pts.count - 1) / 2], mid)
        let c = curveControl(Pt(x: 0, y: 0), mid, Pt(x: 200, y: 0))
        XCTAssertEqual(c, Pt(x: 100, y: -120))
        for i in 0..<pts.count {
            near(pts[i], quadAt(Pt(x: 0, y: 0), c, Pt(x: 200, y: 0), Double(i) / Double(pts.count - 1)), digits: 9)
        }
        XCTAssertEqual(readShape(strokeWithShape(stroke([Pt(x: 0, y: 0), Pt(x: 200, y: 0)], "line"), bent))?.kind, .curve)
    }

    func testTheSampleCountFollowsArcLengthOddClamped() {
        XCTAssertEqual(curvePoints(Pt(x: 0, y: 0), Pt(x: 10, y: 5), Pt(x: 20, y: 0)).count, 17)
        XCTAssertEqual(curvePoints(Pt(x: 0, y: 0), Pt(x: 150, y: 1), Pt(x: 300, y: 0)).count, 101)
        XCTAssertEqual(curvePoints(Pt(x: 0, y: 0), Pt(x: 1000, y: 1), Pt(x: 2000, y: 0)).count, 129)
    }

    func testABendHandleBackOnTheChordStraightensTheCurveIntoATwoPointLine() {
        let curve = dragHandle(line, 2, to: Pt(x: 100, y: -60), free)
        let straight = dragHandle(curve, 2, to: Pt(x: 90, y: 3), ShapeDragOptions(zoom: 1))
        XCTAssertEqual(straight, .line(a: Pt(x: 0, y: 0), b: Pt(x: 200, y: 0)))
        XCTAssertEqual(shapePoints(straight).count, 2)
        // A line's bend handle left on the chord changes nothing.
        XCTAssertEqual(dragHandle(line, 2, to: Pt(x: 100, y: 2), ShapeDragOptions(zoom: 1)), line)
    }

    func testAnEndpointDragKeepsTheBendRelativeToTheChord() {
        let curve = QuadCurve(p0: Pt(x: 0, y: 0), m: Pt(x: 100, y: -50), p2: Pt(x: 200, y: 0))
        let next = curveWithEnds(curve, curve.p0, Pt(x: 0, y: 200))
        // Chord turned 90° and kept its length: the bend turns with it.
        near(next.m, Pt(x: 50, y: 100), digits: 9)
        guard case .curve(let dragged) = dragHandle(.curve(curve), 1, to: Pt(x: 400, y: 0), free) else { return XCTFail("curve") }
        near(dragged.m, Pt(x: 200, y: -100), digits: 9)
    }

    func testLineEndpointsMoveAndSnap() {
        XCTAssertEqual(shapePoints(dragHandle(line, 1, to: Pt(x: 150, y: 40), free)), [Pt(x: 0, y: 0), Pt(x: 150, y: 40)])
    }

    // MARK: - Snapping (§4)

    func testAlignsToAnotherVertexsXOrYWithinEightScreenPoints() {
        let others = [Pt(x: 0, y: 0), Pt(x: 100, y: 60)]
        XCTAssertEqual(snapPoint(Pt(x: 96, y: 30), others: others, anchors: [], ShapeDragOptions(zoom: 1)), Pt(x: 100, y: 30))
        // At 2× zoom, 8 screen pt is 4 page pt: 95 is too far.
        XCTAssertEqual(snapPoint(Pt(x: 95, y: 30), others: others, anchors: [], ShapeDragOptions(zoom: 2)), Pt(x: 95, y: 30))
        // Both axes at once keep a rectangle's corner square.
        XCTAssertEqual(snapPoint(Pt(x: 3, y: 57), others: others, anchors: [], ShapeDragOptions(zoom: 1)), Pt(x: 0, y: 60))
        XCTAssertEqual(snapPoint(Pt(x: 96, y: 30), others: others, anchors: [], ShapeDragOptions(zoom: 1, snap: false)), Pt(x: 96, y: 30))
    }

    func testSnapsAnEdgeToTheNearest15DegreeStepWithin4Degrees() {
        let anchor = Pt(x: 0, y: 0)
        func deg(_ d: Double) -> Pt { Pt(x: 100 * cos(d * Double.pi / 180), y: 100 * sin(d * Double.pi / 180)) }
        near(snapPoint(deg(47), others: [], anchors: [anchor], ShapeDragOptions(zoom: 1)), deg(45), digits: 9)
        near(snapPoint(deg(52), others: [], anchors: [anchor], ShapeDragOptions(zoom: 1)), deg(52), digits: 9)
        // Shift: strict 15° steps.
        near(snapPoint(deg(52), others: [], anchors: [anchor], ShapeDragOptions(zoom: 1, strict: true)), deg(45), digits: 9)
    }

    func testARectangleCornerDragSnapsSquare() throws {
        let rect = try XCTUnwrap(readShape(stroke(shapePath(.rect, Pt(x: 0, y: 0), Pt(x: 100, y: 60), 2))))
        let pts = shapePoints(dragHandle(rect, 2, to: Pt(x: 124, y: 63), ShapeDragOptions(zoom: 1)))
        XCTAssertEqual(pts[2], Pt(x: 124, y: 60))
    }

    // MARK: - Hold-to-snap curve (§5)

    func testAGentlyCurvedHeldStrokeBecomesACurveAndAStraightOneStaysALine() throws {
        let raw = (0...60).map { i -> Pt in
            let t = Double(i) / 60
            return Pt(x: 300 * t + sin(Double(i) * 1.7) * 0.6, y: -240 * t * (1 - t) + cos(Double(i) * 1.3) * 0.6)
        }
        XCTAssertNotNil(fitHoldCurve(raw))
        let shape = try XCTUnwrap(recognizeShape(raw, 10))
        XCTAssertEqual(shape.kind, .curve)
        XCTAssertEqual(shape.path.count % 2, 1)
        XCTAssertNotNil(shape.curve)
        let flat = (0...30).map { i in Pt(x: Double(i) * 10, y: sin(Double(i)) * 3) }
        XCTAssertEqual(recognizeShape(flat, 10)?.kind, .line)
    }

    func testAClosedLoopIsNeverACurve() {
        let loop = (0...48).map { i in
            Pt(x: 100 + 80 * cos(Double(i) / 48 * Double.pi * 2), y: 100 + 80 * sin(Double(i) / 48 * Double.pi * 2))
        }
        XCTAssertNil(fitHoldCurve(loop))
    }

    // MARK: - kshape in the file (SHP-16)

    private func roundTrip(_ s: Stroke) throws -> Stroke {
        let xml = """
        <?xml version="1.0" standalone="no"?>
        <xournal fileversion="4"><page width="100" height="100"><layer>\(strokeXML(s))</layer></page></xournal>
        """
        let doc = try read(data: Data(xml.utf8))
        guard case .stroke(let back)? = doc.pages.first?.layers.first?.elements.first else {
            XCTFail("no stroke")
            return s
        }
        return back
    }

    func testTheShapesToolWritesTheHintAndItRoundTrips() throws {
        let made = shapeStroke(.ellipse, Pt(x: 0, y: 0), Pt(x: 60, y: 30), black, 2)
        XCTAssertEqual(made.kshape, "ellipse")
        XCTAssertEqual(shapeStroke(.doubleArrow, Pt(x: 0, y: 0), Pt(x: 60, y: 30), black, 2).kshape, "darrow")
        XCTAssertEqual(shapeStroke(.rect, Pt(x: 0, y: 0), Pt(x: 60, y: 30), black, 2).kshape, "poly")
        XCTAssertNil(shapeStroke(.axes, Pt(x: 0, y: 0), Pt(x: 60, y: 30), black, 2).kshape)
        XCTAssertEqual(try roundTrip(made).kshape, "ellipse")
        XCTAssertEqual(strokeToNode(made).attrs.map(\.name), ["tool", "color", "width", "capStyle", "kshape"])
    }

    func testAStrokeWithoutTheHintLoadsAndAnUnknownValueLoadsAndIsIgnored() throws {
        let plain = try roundTrip(stroke([Pt(x: 0, y: 0), Pt(x: 40, y: 0), Pt(x: 20, y: 30), Pt(x: 0, y: 0)]))
        XCTAssertNil(plain.kshape)
        XCTAssertEqual(readShape(plain)?.kind, .poly)
        let odd = try roundTrip(stroke([Pt(x: 0, y: 0), Pt(x: 40, y: 0), Pt(x: 20, y: 30), Pt(x: 0, y: 0)], "hexagon-v9"))
        XCTAssertEqual(odd.kshape, "hexagon-v9")
        XCTAssertEqual(readShape(odd)?.kind, .poly)
    }

    func testAnEditChangesTheHintWithTheKindAndKeepsTheStrokesStyle() throws {
        let s = Stroke(
            tool: "highlighter",
            color: black,
            width: 2,
            points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 200, y: 0, z: -1)],
            fill: 80,
            dashes: [6, 3],
            kshape: "line"
        )
        let bent = strokeWithShape(s, dragHandle(try XCTUnwrap(readShape(s)), 2, to: Pt(x: 100, y: 50), free))
        XCTAssertEqual(bent.kshape, "curve")
        XCTAssertEqual(bent.fill, 80)
        XCTAssertEqual(bent.dashes, [6, 3])
        XCTAssertEqual(bent.tool, "highlighter")
        XCTAssertEqual(bent.width, 2)
        XCTAssertTrue(bent.points.allSatisfy { $0.z == -1 })
        XCTAssertEqual(try roundTrip(bent).kshape, "curve")
    }

    // MARK: - iOS extras: the hint survives transforms and copies (§1.1)

    func testTheHintSurvivesMoveScaleRotateRestyleAndCopy() throws {
        let s = shapeStroke(.rect, Pt(x: 0, y: 0), Pt(x: 60, y: 30), black, 2)
        let element = Element.stroke(s)
        let transformed: [Element?] = [
            cloneElement(element),
            translateElement(element, 5, 5),
            rotateElement(element, 30, 15, 0.3),
            scaleElement(element, 2, 1.5, 0, 0),
            recolorElement(element, Rgba(r: 255, g: 0, b: 0)),
            setStrokeWidth(element, 4),
        ]
        for next in transformed {
            guard case .stroke(let out)? = next else { return XCTFail("not a stroke") }
            XCTAssertEqual(out.kshape, "poly")
        }
        // Hold-to-snap results carry the recognised kind's hint; a ruler line is a `line`.
        XCTAssertEqual(pathStroke(.pen, [Pt(x: 0, y: 0), Pt(x: 9, y: 9)], black, 2, kind: "line").kshape, "line")
        XCTAssertEqual(pathStroke(.pen, tri, black, 2, kind: "triangle").kshape, "poly")
        XCTAssertNil(pathStroke(.pen, tri, black, 2).kshape)
        XCTAssertEqual(withFill(withKShape(s, "poly"), 80).kshape, "poly")
    }
}
