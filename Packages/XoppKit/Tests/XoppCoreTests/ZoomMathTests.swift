import XCTest
import XoppCore

/// Port of the limits case in `ui/zoom.test.ts`.
final class ZoomMathTests: XCTestCase {
    func testKeepsAPageAtLeastAThirdOfTheViewportWide() {
        let minZoom = ZoomMath.minimumZoom(pageWidth: 595, viewportWidth: 900)
        XCTAssertEqual(minZoom * 595, 300, accuracy: 0.5)
        XCTAssertEqual(ZoomMath.clampZoom(0.01, minimum: minZoom), minZoom, accuracy: 1e-5)
        XCTAssertEqual(ZoomMath.clampZoom(40, minimum: minZoom), 8)
    }

    func testMinimumZoomClampsAndRejectsEmptyInput() {
        XCTAssertEqual(ZoomMath.minimumZoom(pageWidth: 0, viewportWidth: 900), 0.35)
        XCTAssertEqual(ZoomMath.minimumZoom(pageWidth: 595, viewportWidth: 0), 0.35)
        // A very wide viewport would zoom past 1; the floor stays at 1.
        XCTAssertEqual(ZoomMath.minimumZoom(pageWidth: 100, viewportWidth: 10_000), 1)
        // A narrow viewport stays at the 0.2 floor.
        XCTAssertEqual(ZoomMath.minimumZoom(pageWidth: 2000, viewportWidth: 100), 0.2)
        XCTAssertEqual(ZoomMath.clampZoom(.nan, minimum: 0.4), 0.4)
        XCTAssertEqual(ZoomMath.clampZoom(2, minimum: .nan), 2)
    }

    func testNearestPageIsTheOneWhoseCentreIsClosest() {
        let layout = ZoomMath.layout(pageSizes: [
            (width: 595, height: 842),
            (width: 595, height: 842),
            (width: 400, height: 600),
        ])
        XCTAssertEqual(layout.pages.count, 3)
        XCTAssertEqual(layout.pages[0].y, ZoomMath.pageGap)
        XCTAssertEqual(layout.contentWidth, 595)
        XCTAssertGreaterThan(layout.pages[2].x, 0)
        let firstCentre = layout.pages[0].y + layout.pages[0].height / 2
        XCTAssertEqual(ZoomMath.pageNearestCenter(layout.pages, contentMidY: firstCentre), 0)
        let secondCentre = layout.pages[1].y + layout.pages[1].height / 2
        XCTAssertEqual(ZoomMath.pageNearestCenter(layout.pages, contentMidY: secondCentre), 1)
        XCTAssertEqual(ZoomMath.pageNearestCenter(layout.pages, contentMidY: layout.contentHeight), 2)
    }
}
