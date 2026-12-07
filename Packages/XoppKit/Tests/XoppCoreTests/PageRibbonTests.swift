import XCTest
@testable import XoppCore

/// PDF-10 ribbon geometry and PDF-09 current section.
final class PageRibbonTests: XCTestCase {
    /// An A4 page's frame on screen at `zoom`, with its top-left at (10, 100).
    private func page(zoom: Double) -> Box {
        Box(minX: 10, minY: 100, maxX: 10 + 595 * zoom, maxY: 100 + 842 * zoom)
    }

    func testPDF10_RibbonKeepsItsSizeAndCornerAtEveryZoom() throws {
        for zoom in [0.5, 1.0, 2.0] {
            let frame = page(zoom: zoom)
            let target = try XCTUnwrap(PageRibbon.target(page: frame), "zoom \(zoom)")
            XCTAssertEqual(target.maxX - target.minX, 44, accuracy: 1e-9)
            XCTAssertEqual(target.maxY - target.minY, 44, accuracy: 1e-9)
            // The 22 pt glyph in the middle sits 12 pt in from the page's top and right edges.
            XCTAssertEqual((target.minX + target.maxX) / 2 + 11, frame.maxX - 12, accuracy: 1e-9)
            XCTAssertEqual((target.minY + target.maxY) / 2 - 11, frame.minY + 12, accuracy: 1e-9)
            // The whole target is on the page.
            XCTAssertLessThanOrEqual(target.maxX, frame.maxX)
            XCTAssertGreaterThanOrEqual(target.minY, frame.minY)
        }
    }

    func testPDF10_HiddenWhenThePageIsNarrowerThan160() {
        XCTAssertNil(PageRibbon.target(page: Box(minX: 0, minY: 0, maxX: 159.9, maxY: 300)))
        XCTAssertNotNil(PageRibbon.target(page: Box(minX: 0, minY: 0, maxX: 160, maxY: 300)))
        XCTAssertNil(PageRibbon.target(page: page(zoom: 0.2)))
    }

    func testPDF10_MovesLeftOfAControlOverTheCorner() throws {
        let frame = page(zoom: 1)
        let control = Box(minX: frame.maxX - 60, minY: 108, maxX: frame.maxX - 16, maxY: 152)
        let target = try XCTUnwrap(PageRibbon.target(page: frame, avoiding: [control]))
        XCTAssertEqual(target.maxX, control.minX, accuracy: 1e-9)
        XCTAssertEqual(target.maxX - target.minX, 44, accuracy: 1e-9)
        // A control elsewhere changes nothing.
        let far = Box(minX: 0, minY: 600, maxX: 40, maxY: 640)
        XCTAssertEqual(PageRibbon.target(page: frame, avoiding: [far]), PageRibbon.target(page: frame))
    }

    func testPDF10_FingerAndPointerHitButPencilNeverDoes() throws {
        let box = try XCTUnwrap(PageRibbon.target(page: page(zoom: 1)))
        let centre = Pt(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
        let targets = [2: box]
        XCTAssertEqual(PageRibbon.hit(.finger, at: centre, targets: targets), 2)
        XCTAssertEqual(PageRibbon.hit(.pointer, at: centre, targets: targets), 2)
        XCTAssertNil(PageRibbon.hit(.pencil, at: centre, targets: targets))
        XCTAssertNil(PageRibbon.hit(.finger, at: Pt(x: box.minX - 1, y: centre.y), targets: targets))
    }

    func testPDF10_ATapMovesTenPointsAtMost() {
        XCTAssertTrue(PageRibbon.isTap(from: Pt(x: 0, y: 0), to: Pt(x: 6, y: 8)))
        XCTAssertFalse(PageRibbon.isTap(from: Pt(x: 0, y: 0), to: Pt(x: 8, y: 8)))
    }

    func testPDF09_CurrentSectionIsTheLatestHeadingAtOrBeforeThePage() {
        let pages: [Int?] = [0, 2, 2, 5]
        XCTAssertEqual(OutlineSection.row(pages: pages, current: 0), 0)
        XCTAssertEqual(OutlineSection.row(pages: pages, current: 1), 0)
        XCTAssertEqual(OutlineSection.row(pages: pages, current: 2), 2)
        XCTAssertEqual(OutlineSection.row(pages: pages, current: 9), 3)
        // Before the first heading, and rows without a page.
        XCTAssertNil(OutlineSection.row(pages: [3, nil], current: 1))
        XCTAssertNil(OutlineSection.row(pages: [], current: 0))
        // Out-of-order entries still pick the nearest page.
        XCTAssertEqual(OutlineSection.row(pages: [0, 2, 1], current: 1), 2)
    }
}
