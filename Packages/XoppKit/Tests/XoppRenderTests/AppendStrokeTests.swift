import XCTest
import XoppCore
@testable import XoppRender

final class AppendStrokeTests: XCTestCase {
    func testAppendsTheLastStrokeOfTheTopLayer() {
        let older = makeStroke()
        let stroke = makeStroke()
        XCTAssertTrue(canAppendStroke(page([layer([older, stroke])]), layerIndex: 0, stroke))
    }

    func testAllowsEmptyOrHiddenLayersAbove() {
        let stroke = makeStroke()
        let layers = [
            layer([stroke]),
            layer([]),
            layer([makeStroke()], visible: false),
        ]
        XCTAssertTrue(canAppendStroke(page(layers), layerIndex: 0, stroke))
    }

    func testRefusesWhenAVisibleLayerAboveHasElements() {
        let stroke = makeStroke()
        XCTAssertFalse(canAppendStroke(page([layer([stroke]), layer([makeStroke()])]), layerIndex: 0, stroke))
    }

    func testRefusesWhenTheStrokeIsNotLastOrTheLayerIsHiddenOrMissing() {
        let stroke = makeStroke()
        XCTAssertFalse(canAppendStroke(page([layer([stroke, makeStroke()])]), layerIndex: 0, stroke))
        XCTAssertFalse(canAppendStroke(page([layer([stroke], visible: false)]), layerIndex: 0, stroke))
        XCTAssertFalse(canAppendStroke(page([layer([stroke])]), layerIndex: 3, stroke))
    }
}

private func makeStroke() -> Stroke {
    Stroke(
        tool: "pen",
        color: black,
        width: 1,
        points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 5, y: 5, z: -1)]
    )
}

private func layer(_ elements: [Stroke], visible: Bool = true) -> Layer {
    Layer(name: nil, elements: elements.map { .stroke($0) }, node: XmlElement(name: "layer"), visible: visible)
}

private func page(_ layers: [Layer]) -> Page {
    Page(
        width: 100,
        height: 100,
        background: .solid(color: white, style: "plain", config: ""),
        layers: layers,
        node: XmlElement(name: "page")
    )
}
