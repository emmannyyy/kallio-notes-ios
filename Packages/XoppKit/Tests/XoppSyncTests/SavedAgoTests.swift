import XCTest
@testable import XoppSync

final class SavedAgoTests: XCTestCase {
    func testSaysJustNowThenMinutes() {
        let now = Date(timeIntervalSince1970: 1_763_467_200).timeIntervalSince1970 * 1000
        XCTAssertEqual(savedAgo(then: now - 5_000, now: now), "just now")
        XCTAssertEqual(savedAgo(then: now - 2 * 60_000, now: now), "2 min ago")
    }
}
