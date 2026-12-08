import XCTest
@testable import KallioMac

final class BarLayoutTests: XCTestCase {
    func testWideBarShowsEverything() {
        let layout = BarLayout.fit(width: 1300)
        XCTAssertTrue(layout.showFavourites)
        XCTAssertTrue(layout.showFind)
        XCTAssertTrue(layout.showShare)
        XCTAssertTrue(layout.showPageChip)
    }

    func testFavouritesBreakpoint() {
        XCTAssertTrue(BarLayout.fit(width: 1024).showFavourites)
        let justUnder = BarLayout.fit(width: 1023)
        XCTAssertFalse(justUnder.showFavourites)
        XCTAssertTrue(justUnder.showFind)
    }

    func testFindBreakpoint() {
        let justUnder = BarLayout.fit(width: 719)
        XCTAssertFalse(justUnder.showFind)
        XCTAssertTrue(justUnder.showShare)
    }

    func testShareBreakpoint() {
        let justUnder = BarLayout.fit(width: 679)
        XCTAssertFalse(justUnder.showShare)
        XCTAssertTrue(justUnder.showPageChip)
    }

    func testPageChipBreakpoint() {
        let justUnder = BarLayout.fit(width: 619)
        XCTAssertFalse(justUnder.showPageChip)
    }

    /// The narrowest the editor item can be (`EditorWindowController`): only the fixed items fit.
    func testNarrowestBarDropsEveryOptionalItem() {
        let layout = BarLayout.fit(width: 560)
        XCTAssertFalse(layout.showFavourites)
        XCTAssertFalse(layout.showFind)
        XCTAssertFalse(layout.showShare)
        XCTAssertFalse(layout.showPageChip)
    }

    func testBoundariesTurnOnInOrder() {
        XCTAssertFalse(BarLayout.fit(width: 619).showPageChip)
        XCTAssertTrue(BarLayout.fit(width: 620).showPageChip)

        XCTAssertFalse(BarLayout.fit(width: 679).showShare)
        XCTAssertTrue(BarLayout.fit(width: 680).showShare)

        XCTAssertFalse(BarLayout.fit(width: 719).showFind)
        XCTAssertTrue(BarLayout.fit(width: 720).showFind)

        XCTAssertFalse(BarLayout.fit(width: 1023).showFavourites)
        XCTAssertTrue(BarLayout.fit(width: 1024).showFavourites)
    }
}
