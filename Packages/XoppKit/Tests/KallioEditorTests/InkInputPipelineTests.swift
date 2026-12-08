import CoreGraphics
import KallioEditor
import XCTest
import XoppCore
import XoppRender

final class InkInputPipelineTests: XCTestCase {
    private let anchor = StrokeAnchor(
        pageIndex: 3,
        pageFrame: CGRect(x: 10, y: 20, width: 600, height: 800),
        zoom: 2,
        contentOffset: CGPoint(x: 30, y: 50),
        screenScale: 2,
        pageWidth: 600,
        pageHeight: 800
    )

    func testPageAndScreenPointsAreInverses() {
        let screen = InkGeometry.screenPoint(page: CGPoint(x: 100, y: 200), anchor: anchor)
        XCTAssertEqual(screen, CGPoint(x: 190, y: 390))
        XCTAssertEqual(InkGeometry.pagePoint(screen: screen, anchor: anchor), CGPoint(x: 100, y: 200))
        // A point off the page is clamped to it.
        XCTAssertEqual(InkGeometry.pagePoint(screen: CGPoint(x: -500, y: 90_000), anchor: anchor), CGPoint(x: 0, y: 800))
        XCTAssertEqual(InkGeometry.inkView(anchor: anchor), InkView(x: 5, y: 5, sx: 4, sy: 4))
        XCTAssertEqual(InkGeometry.pageClip(anchor: anchor), CGRect(x: -20, y: -20, width: 2400, height: 3200))
    }

    func testASampleFlowBecomesAStrokeWithoutThePredictedPoints() throws {
        let surface = Surface()
        let counters = PerfCounters()
        let pipeline = InkInputPipeline(surface: surface, counters: counters)
        begin(pipeline, at: InkSample(x: 100, y: 100, time: 0))
        XCTAssertTrue(pipeline.isDrawing)
        XCTAssertEqual(pipeline.pageIndex, 3)
        XCTAssertEqual(counters.snapshot.wetFullRedraws, 1)

        pipeline.move(
            coalesced: [InkSample(x: 110, y: 100, time: 8), InkSample(x: 120, y: 100, time: 16)],
            predicted: [InkSample(x: 400, y: 100, time: 24)]
        )
        XCTAssertFalse(surface.dirty.isEmpty)

        // Pen-up: the last coalesced samples, then the lift.
        let lift = InkSample(x: 130, y: 100, time: 24)
        let finished = try XCTUnwrap(pipeline.end(coalesced: [lift], sample: lift))
        guard case .stroke(let stroke) = finished else { return XCTFail("not a stroke") }
        XCTAssertFalse(pipeline.isDrawing)
        XCTAssertEqual(stroke.points.first?.x, 100)
        XCTAssertEqual(stroke.points.last?.x, 130)
        XCTAssertTrue(stroke.points.allSatisfy { $0.x <= 130 })
    }

    func testPressureIsUsedOnlyByAFountainPen() throws {
        // The pipeline holds its surface weakly.
        let surface = Surface()
        let pipeline = InkInputPipeline(surface: surface, counters: PerfCounters())
        begin(pipeline, at: InkSample(x: 100, y: 100, time: 0, pressure: 1), penType: .fountain, pointer: "pen")
        pipeline.move(coalesced: [InkSample(x: 120, y: 100, time: 8, pressure: 1)], predicted: [])
        guard case .stroke(let stroke) = try XCTUnwrap(pipeline.end(sample: InkSample(x: 140, y: 100, time: 16, pressure: 1))) else {
            return XCTFail("not a stroke")
        }
        XCTAssertEqual(stroke.points[0].z, fountainPressure(1) * 2, accuracy: 1e-9)

        begin(pipeline, at: InkSample(x: 100, y: 100, time: 0, pressure: 1), penType: .ball, pointer: "pen")
        guard case .stroke(let ball) = try XCTUnwrap(pipeline.end(sample: InkSample(x: 140, y: 100, time: 8, pressure: 1))) else {
            return XCTFail("not a stroke")
        }
        XCTAssertTrue(ball.points.allSatisfy { $0.z == noPressure })
        withExtendedLifetime(surface) {}
    }

    func testCancelDropsTheStrokeAndClearsTheOverlay() {
        let surface = Surface()
        let pipeline = InkInputPipeline(surface: surface, counters: PerfCounters())
        begin(pipeline, at: InkSample(x: 100, y: 100, time: 0))
        pipeline.cancel()
        XCTAssertFalse(pipeline.isDrawing)
        XCTAssertFalse(surface.hasInk)
        XCTAssertNil(pipeline.end(sample: InkSample(x: 110, y: 100, time: 8)))
    }

    private func begin(
        _ pipeline: InkInputPipeline,
        at sample: InkSample,
        penType: PenType = .ball,
        pointer: String = "mouse"
    ) {
        pipeline.begin(
            pageIndex: anchor.pageIndex,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            tool: .pen,
            color: black,
            width: 2,
            sample: sample,
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor),
            penType: penType,
            pointer: pointer
        )
    }

    private final class Surface: WetInkSurface {
        let canvasWidth = 2048
        let canvasHeight = 2048
        private(set) var dirty: [CGRect] = []
        private(set) var hasInk = false

        func invalidatePixels(_ rect: CGRect) {
            dirty.append(rect)
            hasInk = true
        }

        func setHighlighterCompositing(_ on: Bool) {}
        func clearInk() { hasInk = false }
        func handOff(render: (CGContext, CGRect) -> Void) {}
    }
}
