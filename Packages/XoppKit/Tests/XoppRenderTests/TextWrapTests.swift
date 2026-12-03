import XCTest
import XoppCore
@testable import XoppRender

/// TXT-05: a text box's wrap width, baked in as newlines when it commits (port of `e2e/text-wrap.pw.ts`).
final class TextWrapTests: XCTestCase {
    private let long = "Supply and demand set the market price of a good, while elasticity measures how strongly the quantity responds to a change in price"

    func testBakesEveryLineWithinTheWrapWidth() {
        let baked = bakeTextWraps(font: "Sans", size: 12, text: long, wrap: 200)
        let lines = baked.components(separatedBy: "\n")
        XCTAssertGreaterThanOrEqual(lines.count, 4, baked)
        XCTAssertEqual(lines.joined(separator: " "), long)
        for line in lines {
            XCTAssertFalse(line.hasPrefix(" ") || line.hasSuffix(" "), "white space at a break is dropped: '\(line)'")
            XCTAssertLessThanOrEqual(measureTextLine(font: "Sans", size: 12, text: line), 200.01, line)
        }
    }

    func testRendersBakedTextExactlyAsTheWrappedBox() {
        // The baked text without a wrap lays out on the same lines as the original with one.
        let wrapped = TextBox(kind: .text, font: "Sans", size: 12, color: black, matrix: .identity, text: long, wrap: 180)
        let baked = TextBox(
            kind: .text, font: "Sans", size: 12, color: black, matrix: .identity,
            text: bakeTextWraps(font: "Sans", size: 12, text: long, wrap: 180)
        )
        XCTAssertEqual(TextMeasure.layout(wrapped).lines.map(\.text), TextMeasure.layout(baked).lines.map(\.text))
        // Baking twice changes nothing.
        XCTAssertEqual(bakeTextWraps(font: "Sans", size: 12, text: baked.text, wrap: 180), baked.text)
    }

    func testKeepsExistingBreaksAndOverlongWords() {
        let text = "short\n\nSupercalifragilisticexpialidocious word"
        let baked = bakeTextWraps(font: "Sans", size: 12, text: text, wrap: 60)
        let lines = baked.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "short")
        XCTAssertEqual(lines[1], "")
        XCTAssertEqual(lines[2], "Supercalifragilisticexpialidocious", "a word wider than the wrap keeps its own line")
        XCTAssertEqual(lines[3], "word")
    }

    func testEditorMetricsUseTheWrapWidth() {
        let free = textEditorMetrics(font: "Sans", size: 12, text: long)
        let wrapped = textEditorMetrics(font: "Sans", size: 12, text: long, wrap: 200)
        XCTAssertGreaterThan(free.width, 400)
        XCTAssertEqual(wrapped.width, 200, accuracy: 0.5)
        XCTAssertGreaterThan(wrapped.height, free.height * 3)
    }

    func testOnlyFilesThatUseWrapKeepTheAttribute() {
        let document = blankLinedDocument()
        XCTAssertFalse(usesWrap(document))
        let page = document.pages[0]
        let box = TextBox(kind: .text, font: "Sans", size: 12, color: black, matrix: .identity, text: "older", wrap: 150)
        page.layers[0].elements.append(.text(box))
        XCTAssertTrue(usesWrap(document))
        guard case .text(let revised)? = revisedText(box, text: "older", font: "Sans", size: 12, color: black, wrap: 180) else {
            return XCTFail("revisedText returned nil")
        }
        XCTAssertEqual(revised.wrap, 180)
        XCTAssertNil(revisedText(box, text: "", font: "Sans", size: 12, color: black, wrap: 180))
    }
}
