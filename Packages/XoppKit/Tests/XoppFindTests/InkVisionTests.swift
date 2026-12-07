import XCTest
import XoppCore
@testable import XoppFind

/// Real Vision on the synthetic handwriting fixture (`Fixtures/README.md`).
final class InkVisionTests: XCTestCase {
    /// Query → the lines (from 0) it is written on.
    private let queries: [(String, [Int])] = [
        ("demand", [0, 3]), ("newton", [1]), ("photosynthesis", [2]), ("elasticity", [3]),
        ("brown fox", [4]), ("momentum", [5]), ("inflation", [6]), ("kinetic", [7]),
    ]

    func testFindsHandwrittenWordsWhereTheyWereDrawn() throws {
        let document = try handwritingDocument()
        XCTAssertEqual(document.pages.count, 2)
        let recognizer = VisionInkRecognizer(preferredLanguages: ["en-US"])
        XCTAssertTrue(recognizer.engine.hasPrefix("vision-"))
        XCTAssertEqual(recognizer.languages, ["en-US"])

        for (number, page) in document.pages.enumerated() {
            let snapshot = InkPageSnapshot(page: page)
            let raster = try XCTUnwrap(InkPageRaster.render(snapshot))
            let lines = try recognizer.recognize(raster)
            let entry = InkPageEntry(lines: lines)
            var found: [String] = []
            for (query, expected) in queries {
                let matches = InkMatcher.matches(query: query, key: "p", entry: entry)
                guard !matches.isEmpty else { continue }
                found.append(query)
                for match in matches {
                    for box in match.boxes {
                        XCTAssertTrue(
                            expected.contains { Self.region(line: $0).contains(CGPoint(x: box.rect.midX, y: box.rect.midY)) },
                            "page \(number + 1) \(query): box \(box) is not on line \(expected)"
                        )
                    }
                }
            }
            let words = lines.flatMap(\.wordBoxes)
            print("FIND-TIMING vision page=\(number + 1) found=\(found.count)/\(queries.count) lines=\(lines.count) wordBoxes=\(words.compactMap { $0 }.count)/\(words.count) text=\(lines.compactMap { $0.candidates.first?.text }.joined(separator: " | "))")
            XCTAssertGreaterThanOrEqual(found.count, 6, "page \(number + 1) found only \(found)")
        }
    }

    /// A word box is narrower than its line, so the highlight is the word, not the whole line.
    func testWordBoxIsTheWordNotTheLine() throws {
        let page = try handwritingDocument().pages[1]
        let recognizer = VisionInkRecognizer(preferredLanguages: ["en-US"])
        let lines = try recognizer.recognize(XCTUnwrap(InkPageRaster.render(InkPageSnapshot(page: page))))
        let match = try XCTUnwrap(InkMatcher.matches(query: "elasticity", key: "p", entry: InkPageEntry(lines: lines)).first)
        XCTAssertEqual(match.boxes.count, 1)
        XCTAssertLessThan(match.boxes[0].width, match.lineBox.width * 0.7)
        // "price elasticity of demand": the second word, so right of the line's start.
        XCTAssertGreaterThan(match.boxes[0].x, match.lineBox.x + 30)
    }

    /// Where fixture line `i` was drawn: baseline y = 90 + 48 i with a small slope, x from 50.
    private static func region(line: Int) -> CGRect {
        CGRect(x: 40, y: 90 + 48 * Double(line) - 32, width: 520, height: 46)
    }
}
