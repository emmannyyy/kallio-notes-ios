import XCTest
import XoppCore
@testable import KallioMac

final class PageMountTests: XCTestCase {
    private static let a4 = (width: 595.28, height: 841.89)
    private let layout = ZoomMath.layout(pageSizes: Array(repeating: PageMountTests.a4, count: 500))
    private var mount: PageMount { PageMount(placements: layout.pages) }

    /// SplitMix64, so the random rects are the same on every run.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func bruteForce(_ rect: CGRect) -> [Int] {
        layout.pages.indices.filter {
            let page = layout.pages[$0]
            return rect.minY < page.y + page.height && rect.maxY > page.y
        }
    }

    private func randomRects(_ count: Int) -> [CGRect] {
        var random = Seeded(state: 42)
        return (0..<count).map { _ in
            CGRect(
                x: Double.random(in: -300...900, using: &random),
                y: Double.random(in: -2000...(layout.contentHeight + 2000), using: &random),
                width: Double.random(in: 1...2000, using: &random),
                height: Double.random(in: 1...3000, using: &random)
            )
        }
    }

    func testPagesIntersectingEqualsTheBruteForceFilter() {
        for rect in randomRects(1000) {
            XCTAssertEqual(Array(mount.pages(intersecting: rect)), bruteForce(rect), "\(rect)")
        }
    }

    func testMountedIsTheViewportPlusOneViewportHeightEachWay() {
        for visible in randomRects(1000) {
            let mounted = mount.mounted(visible: visible)
            let shown = mount.pages(intersecting: visible)
            if !shown.isEmpty {
                XCTAssertLessThanOrEqual(mounted.lowerBound, shown.lowerBound)
                XCTAssertGreaterThanOrEqual(mounted.upperBound, shown.upperBound)
            }
            let grown = CGRect(
                x: visible.minX,
                y: visible.minY - visible.height,
                width: visible.width,
                height: visible.height * 3
            )
            XCTAssertEqual(Array(mounted), bruteForce(grown), "\(visible)")
        }
    }

    func testNothingForAnEmptyRectOrBelowTheLastPage() {
        XCTAssertTrue(mount.pages(intersecting: .null).isEmpty)
        XCTAssertTrue(mount.pages(intersecting: .zero).isEmpty)
        XCTAssertTrue(mount.mounted(visible: .null).isEmpty)
        let below = CGRect(x: 0, y: layout.contentHeight + 10, width: 600, height: 400)
        XCTAssertTrue(mount.pages(intersecting: below).isEmpty)
    }

    func testPageNearestCenterMatchesZoomMath() {
        for visible in randomRects(1000) {
            XCTAssertEqual(
                mount.pageNearestCenter(visible),
                ZoomMath.pageNearestCenter(layout.pages, contentMidY: Double(visible.midY))
            )
        }
        XCTAssertEqual(PageMount(placements: []).pageNearestCenter(.zero), 0)
    }
}
