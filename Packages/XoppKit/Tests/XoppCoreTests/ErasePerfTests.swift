import XCTest
@testable import XoppCore

/// A miss on a dense page must not read stroke points. Release and debug both count walks.
final class ErasePerfTests: XCTestCase {
    func testMissOverFiveThousandStrokesReadsNoPoints() throws {
        let document = blankLinedDocument()
        for i in 0..<5_000 {
            let x = Double(i % 100) * 6
            let y = Double(i / 100) * 6
            _ = try insertStroke(document, pageIndex: 0, stroke: Stroke(
                tool: "pen",
                color: black,
                width: 1.2,
                points: [
                    StrokePoint(x: x, y: y, z: -1),
                    StrokePoint(x: x + 4, y: y + 1, z: -1),
                ]
            ))
        }
        erasePointWalks = 0
        XCTAssertTrue(eraseAt(document, pageIndex: 0, 20_000, 20_000, 5, .standard).isEmpty)
        XCTAssertTrue(eraseAt(document, pageIndex: 0, 20_000, 20_000, 5, .stroke).isEmpty)
        XCTAssertEqual(erasePointWalks, 0)
    }
}
