import XCTest
@testable import XoppCore

/// `createText` / empty-text rule from `edit/objects.ts` and `useMarkup.ts` `commitText`.
final class ObjectsTests: XCTestCase {
    func testPlacedTextUsesTheSaveHandlerAttributeOrder() {
        let placed = placedText(
            x: 80, y: 120.5, text: "Hello\nthere", font: "Sans", size: 12,
            color: Rgba(r: 0, g: 0, b: 0, a: 10)
        )
        guard case .text(let box) = placed else { return XCTFail("expected a text element") }
        XCTAssertEqual(box.color.a, 255)
        let node = textToNode(box)
        XCTAssertEqual(node.attrs.map(\.name), ["font", "size", "x", "y", "color"])
        XCTAssertEqual(node.attrs.map(\.value), ["Sans", "12", "80", "120.5", "#000000ff"])
        if case .text(let body) = node.children.first {
            XCTAssertEqual(body.text, "Hello\nthere")
        } else {
            XCTFail("missing body")
        }
    }

    func testEmptyTextProducesNoElement() {
        XCTAssertNil(placedText(x: 10, y: 20, text: "", font: "Sans", size: 12, color: black))
        let existing = TextBox(
            kind: .text, font: "Sans", size: 12, color: black,
            matrix: .translation(x: 10, y: 20), text: "Hello"
        )
        XCTAssertNil(revisedText(existing, text: "", font: "Sans", size: 12, color: black))
        let kept = revisedText(existing, text: "Hello", font: "Sans", size: 12, color: black)
        guard case .text(let box) = kept else { return XCTFail("expected a revision") }
        XCTAssertEqual(box.text, "Hello")
        XCTAssertEqual(box.matrix.x, 10)
        XCTAssertEqual(box.matrix.y, 20)
    }
}
