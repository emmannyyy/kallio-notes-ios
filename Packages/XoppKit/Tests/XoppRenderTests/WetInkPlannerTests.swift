import XCTest
import XoppCore
@testable import XoppRender

/// Port of the ideas in `ink/wetInk.test.ts`. Counts points the frame would draw, not canvas calls.
final class WetInkPlannerTests: XCTestCase {
    private let pageWidth = 595.0
    private let pageHeight = 842.0

    func testConstantWorkOver600Samples() {
        let canvasWidth = Int(pageWidth * 2)
        let canvasHeight = Int(pageHeight * 2)
        let draft = beginStroke(.pen, color: black, width: 1, sample: sampleAt(0))
        let planner = WetInkPlanner(
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft
        )
        planner.reset()
        let fullBefore = planner.fullRedraws
        let tailBefore = planner.tailDraws
        var perFrame: [Int] = []
        for index in 1...600 {
            let before = draft.points.count
            _ = extendStroke(draft, sampleAt(index))
            let added = draft.points.count - before
            let predicted = [sampleAt(index + 1), sampleAt(index + 2)]
            let frame = planner.frame(predicted: predicted)
            perFrame.append(frame.touchedPoints)
            XCTAssertLessThanOrEqual(
                frame.touchedPoints,
                WetInkPlanner.tailK + 2 + added + predicted.count + 6,
                "frame \(index)"
            )
        }
        XCTAssertLessThanOrEqual(planner.fullRedraws - fullBefore, 1)
        XCTAssertEqual(planner.tailDraws - tailBefore, 600)
        let early = perFrame[10..<60].max() ?? 0
        let late = perFrame.suffix(50).max() ?? 0
        XCTAssertLessThanOrEqual(late, early)
    }

    func testClearsOnlyASmallRectangle() {
        let canvasWidth = Int(pageWidth * 2)
        let canvasHeight = Int(pageHeight * 2)
        let draft = beginStroke(.pen, color: black, width: 1, sample: sampleAt(0))
        let planner = WetInkPlanner(
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft
        )
        planner.reset()
        var areas: [Double] = []
        for index in 1...200 {
            _ = extendStroke(draft, sampleAt(index))
            let frame = planner.frame(predicted: [])
            let region = try! XCTUnwrap(frame.region)
            areas.append(region.width * region.height)
        }
        XCTAssertEqual(areas.count, 200)
        let limit = Double(canvasWidth * canvasHeight) * 0.02
        for area in areas.dropFirst(5) {
            XCTAssertLessThan(area, limit)
        }
    }

    func testRedrawsAnOlderSegmentTheTailCrosses() {
        var path: [Sample] = []
        for index in 0...40 { path.append(Sample(x: 100 + Double(index) * 2, y: 100, pressure: nil)) }
        for index in 1...20 { path.append(Sample(x: 180, y: 100 + Double(index) * 2, pressure: nil)) }
        for index in 1...20 { path.append(Sample(x: 180 - Double(index) * 2, y: 140, pressure: nil)) }
        for index in 1...40 { path.append(Sample(x: 140, y: 140 - Double(index) * 2, pressure: nil)) }
        let draft = beginStroke(.pen, color: black, width: 1, sample: path[0])
        let planner = WetInkPlanner(
            canvasWidth: Int(pageWidth * 2),
            canvasHeight: Int(pageHeight * 2),
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft
        )
        planner.reset()
        var crossingRuns = 0
        for sample in path.dropFirst() {
            _ = extendStroke(draft, sample)
            let frame = planner.frame(predicted: [])
            if sample.x == 140 && abs(sample.y - 100) < 0.5 {
                crossingRuns = frame.runs.count
            }
        }
        XCTAssertGreaterThanOrEqual(crossingRuns, 1)
    }

    func testPredictedSamplesNeverReachTheDraft() {
        let draft = beginStroke(.pen, color: black, width: 2, sample: Sample(x: 10, y: 10, pressure: 0.2))
        let planner = WetInkPlanner(
            canvasWidth: Int(pageWidth),
            canvasHeight: Int(pageHeight),
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft
        )
        planner.reset()
        _ = planner.frame(predicted: [
            Sample(x: 10.1, y: 10, pressure: 0.9),
            Sample(x: 30, y: 10, pressure: 0.9),
        ])
        XCTAssertEqual(draft.points.count, 1)
        XCTAssertEqual(draft.points[0].z, 0.4, accuracy: 1e-9)
        _ = extendStroke(draft, Sample(x: 12, y: 10, pressure: 0.3))
        _ = planner.frame(predicted: [Sample(x: 40, y: 10, pressure: 0.3)])
        XCTAssertEqual(draft.points.map(\.x), [10, 12])
    }

    func testDetailRegionClearRectStaysInOverlayPixels() {
        let view = InkView(x: 200, y: 300, sx: 6, sy: 6)
        let draft = beginStroke(.pen, color: black, width: 1, sample: Sample(x: 210, y: 310, pressure: nil))
        let planner = WetInkPlanner(
            canvasWidth: 600,
            canvasHeight: 400,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft,
            view: view
        )
        planner.reset()
        _ = extendStroke(draft, Sample(x: 220, y: 312, pressure: nil))
        let region = try! XCTUnwrap(planner.frame(predicted: []).region)
        XCTAssertGreaterThanOrEqual(region.minX, 0)
        XCTAssertLessThan(region.minX, 60)
        XCTAssertLessThan(region.minY, 60)
        XCTAssertGreaterThan(region.maxX, 120)
        XCTAssertGreaterThan(region.maxY, 72)
        XCTAssertLessThanOrEqual(region.maxX, 600)
    }

    func testTwoPeeksThenOneFrameMatchOneFrame() {
        let predicted = [Sample(x: 28, y: 40, pressure: 0.4), Sample(x: 32, y: 44, pressure: 0.6)]
        let peeked = makePlanner(samples: 12)
        let once = makePlanner(samples: 12)
        let drawsBefore = peeked.planner.tailDraws
        let firstPeek = peeked.planner.peekRegion(predicted: predicted)
        let secondPeek = peeked.planner.peekRegion(predicted: predicted)
        XCTAssertEqual(peeked.planner.tailDraws, drawsBefore)
        XCTAssertEqual(peeked.planner.fullRedraws, once.planner.fullRedraws)
        XCTAssertEqual(firstPeek, secondPeek)

        let afterPeeks = peeked.planner.frame(predicted: predicted)
        let direct = once.planner.frame(predicted: predicted)
        XCTAssertEqual(afterPeeks.region, direct.region)
        XCTAssertEqual(afterPeeks.region, firstPeek)
        XCTAssertEqual(afterPeeks.runs, direct.runs)
        XCTAssertEqual(afterPeeks.tail, direct.tail)
        XCTAssertEqual(afterPeeks.touchedPoints, direct.touchedPoints)
        XCTAssertEqual(peeked.planner.tailDraws, once.planner.tailDraws)
        XCTAssertEqual(peeked.planner.fullRedraws, once.planner.fullRedraws)

        let cover = CGRect(x: 0, y: 0, width: 80, height: 40)
        let expanded = peeked.planner.frame(predicted: [], mustCover: cover)
        let plain = once.planner.frame(predicted: [])
        let expandedRegion = try! XCTUnwrap(expanded.region)
        XCTAssertLessThanOrEqual(expandedRegion.minX, cover.minX)
        XCTAssertLessThanOrEqual(expandedRegion.minY, cover.minY)
        XCTAssertGreaterThanOrEqual(expandedRegion.maxX, min(cover.maxX, Double(peeked.planner.canvasWidth)))
        XCTAssertGreaterThanOrEqual(expanded.touchedPoints, plain.touchedPoints)
    }

    func testFountainClearRectCoversTheFullWidth() {
        let scale = 8.0
        let width = 6.0
        func at(_ index: Int) -> Sample {
            Sample(x: 100 + Double(index) * 2, y: 300 + sin(Double(index) / 6) * 30, pressure: fountainMax)
        }
        let draft = beginStroke(.pen, color: black, width: width, sample: at(0))
        let planner = WetInkPlanner(
            canvasWidth: Int(pageWidth * scale),
            canvasHeight: Int(pageHeight * scale),
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft
        )
        planner.reset()
        for index in 1...60 {
            _ = extendStroke(draft, at(index))
            let region = try! XCTUnwrap(planner.frame(predicted: []).region)
            let points = draft.points
            let start = max(0, points.count - 2 - WetInkPlanner.tailK)
            for point in points[start...] {
                XCTAssertEqual(point.z, width * fountainMax, accuracy: 1e-9)
                let radius = (point.z / 2) * scale
                XCTAssertLessThanOrEqual(region.minX, point.x * scale - radius)
                XCTAssertLessThanOrEqual(region.minY, point.y * scale - radius)
                XCTAssertGreaterThanOrEqual(region.maxX, point.x * scale + radius)
                XCTAssertGreaterThanOrEqual(region.maxY, point.y * scale + radius)
            }
        }
    }
}

private struct PlannedStroke {
    var planner: WetInkPlanner
}

private func makePlanner(samples: Int) -> PlannedStroke {
    let pageWidth = 595.0
    let pageHeight = 842.0
    let draft = beginStroke(.pen, color: black, width: 2, sample: Sample(x: 20, y: 40, pressure: 0.3))
    let planner = WetInkPlanner(
        canvasWidth: Int(pageWidth),
        canvasHeight: Int(pageHeight),
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        draft: draft
    )
    planner.reset()
    for index in 1...samples {
        _ = extendStroke(draft, Sample(x: 20 + Double(index) * 3, y: 40 + Double(index % 3), pressure: 0.3))
        if index < samples {
            _ = planner.frame(predicted: [])
        }
    }
    return PlannedStroke(planner: planner)
}

private func sampleAt(_ index: Int, pressure: Double? = nil) -> Sample {
    Sample(x: 20 + Double(index) * 0.9, y: 300 + sin(Double(index) / 25) * 40, pressure: pressure)
}
