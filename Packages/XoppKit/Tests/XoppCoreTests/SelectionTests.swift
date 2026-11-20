import XCTest
@testable import XoppCore

/// Ports of `edit/selection.test.ts`, `edit/rotate.test.ts`, and `edit/transform.test.ts`.
final class SelectionTests: XCTestCase {
    private let measure: TextMeasure = { element in
        let lines = element.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let longest = max(lines.map(\.count).max() ?? 1, 1)
        return TextSize(width: Double(longest * 10), height: Double(lines.count * 12))
    }

    private let scaleMeasure: TextMeasure = { element in
        TextSize(
            width: Double(element.text.count) * 10 * (element.size / 12),
            height: 12 * (element.size / 12)
        )
    }

    func testClassifiesALassoPolygon() {
        let triangle = [Pt(x: 0, y: 0), Pt(x: 60, y: 0), Pt(x: 0, y: 60)]
        XCTAssertTrue(pointInPolygon(10, 10, triangle))
        XCTAssertFalse(pointInPolygon(50, 50, triangle))
        XCTAssertFalse(pointInPolygon(10, 10, [triangle[0], triangle[1]]))
        XCTAssertTrue(boxHitsPolygon(Box(minX: 8, minY: 8, maxX: 14, maxY: 14), triangle))
        XCTAssertFalse(boxHitsPolygon(Box(minX: 70, minY: 70, maxX: 80, maxY: 80), triangle))
    }

    func testSelectsTextAndStrokesInsideARectangleOrLasso() {
        let near = text(8, 8, "Hi")
        let far = text(80, 80, "No")
        let crossed = pen(0, 10, 100, 10)
        let outside = pen(90, 90, 110, 90)
        let elements: [Element] = [.text(near), .text(far), .stroke(crossed), .stroke(outside)]
        let triangle = [Pt(x: 0, y: 0), Pt(x: 60, y: 0), Pt(x: 0, y: 60)]
        XCTAssertEqual(indexesInLasso(elements, triangle, measure: measure), [0, 2])
        XCTAssertEqual(
            indexesInRect(elements, Box(minX: 0, minY: 0, maxX: 20, maxY: 20), measure: measure),
            [0, 2]
        )
        let tight = [Pt(x: 45, y: 5), Pt(x: 55, y: 5), Pt(x: 50, y: 15)]
        XCTAssertEqual(indexesInLasso(elements, tight, measure: measure), [2])
        XCTAssertEqual(hitTest(elements, 12, 12, measure: measure), 0)
        XCTAssertEqual(hitTest(elements, 85, 85, measure: measure), 1)
    }

    func testMovesAStrokeAndATextBoxThenRestoresBoth() throws {
        let document = try loadModel(blank())
        let history = History()
        let label = text(10, 20, "Keep", size: 12, color: Rgba(r: 1, g: 2, b: 3))
        history.push([try insertElements(document, pageIndex: 0, elements: [.text(label)])])
        history.push([try insertStroke(document, pageIndex: 0, stroke: pen(0, 0, 30, 0))])
        let selection = Selection(pageIndex: 0, layerIndex: 0, indexes: [0, 1])
        history.push(try moveSelection(document, selection, 5, -2))
        let layer = document.pages[0].layers[0]
        guard case .text(let movedText) = layer.elements[0],
              case .stroke(let movedStroke) = layer.elements[1] else { return XCTFail("kinds") }
        XCTAssertEqual(movedText.matrix.x, 15)
        XCTAssertEqual(movedText.matrix.y, 18)
        XCTAssertEqual(movedText.text, "Keep")
        XCTAssertEqual(movedStroke.points.map { Pt(x: $0.x, y: $0.y) }, [Pt(x: 5, y: -2), Pt(x: 35, y: -2)])
        _ = history.undo(document)
        guard case .text(let backText) = layer.elements[0],
              case .stroke(let backStroke) = layer.elements[1] else { return XCTFail("kinds") }
        XCTAssertEqual(backText.matrix.x, 10)
        XCTAssertEqual(backText.matrix.y, 20)
        XCTAssertEqual(backStroke.points[0].x, 0)
        XCTAssertEqual(backStroke.points[0].y, 0)
        _ = history.redo(document)
        guard case .text(let again) = layer.elements[0] else { return XCTFail("text") }
        XCTAssertEqual(again.matrix.x, 15)
    }

    func testDeletesRecoloursAndPastesANudgedCopy() throws {
        let document = try loadModel(blank())
        let history = History()
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        history.push([try insertElements(document, pageIndex: 0, elements: [
            .text(text(1, 2, "A")),
            .image(texImage("x", 4, 5, 10, 8, png)),
        ])])
        history.push([try insertStroke(document, pageIndex: 0, stroke: pen(0, 0, 8, 0))])
        let all = Selection(pageIndex: 0, layerIndex: 0, indexes: [0, 1, 2])
        let recolored = try recolorSelection(document, all, Rgba(r: 255, g: 0, b: 0))
        history.push(recolored)
        let layer = document.pages[0].layers[0]
        guard case .text(let colored) = layer.elements[0] else { return XCTFail("text") }
        XCTAssertEqual(colored.color.r, 255)
        XCTAssertEqual(colored.color.g, 0)
        XCTAssertEqual(colored.color.b, 0)
        guard case .image(let formula) = layer.elements[1] else { return XCTFail("tex") }
        XCTAssertEqual(formula.kind, .teximage)
        XCTAssertEqual(formula.latex, "x")
        guard case .stroke(let ink) = layer.elements[2] else { return XCTFail("stroke") }
        XCTAssertEqual(ink.color.r, 255)
        XCTAssertEqual(recolored.count, 2)
        let copied = copySelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [2]))
        history.push([try pasteClipboard(document, pageIndex: 0, copied, 1)])
        XCTAssertEqual(layer.elements.count, 4)
        guard case .stroke(let pasted) = layer.elements[3] else { return XCTFail("paste") }
        XCTAssertEqual(pasted.points[0].x, 12)
        XCTAssertEqual(pasted.points[0].y, 12)
        history.push([try pasteClipboard(document, pageIndex: 0, copied, 2)])
        guard case .stroke(let second) = layer.elements[4] else { return XCTFail("paste 2") }
        XCTAssertEqual(second.points[0].x, 24)
        XCTAssertEqual(second.points[0].y, 24)
        history.push(try deleteSelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0, 3])))
        XCTAssertEqual(layer.elements.map(\.kind), ["teximage", "stroke", "stroke"])
        _ = history.undo(document)
        guard case .text(let restored) = layer.elements[0] else { return XCTFail("restored") }
        XCTAssertEqual(restored.text, "A")
        XCTAssertEqual(layer.elements.count, 5)
    }

    func testPastesOntoAnotherPageAndUndoRemovesOnlyThatCopy() throws {
        let document = try loadModel(blank())
        _ = try insertBlankPage(document, 1, like: 0)
        let history = History()
        history.push([try insertStroke(document, pageIndex: 0, stroke: pen(0, 0, 10, 0))])
        let copied = copySelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0]))
        history.push([try pasteClipboard(document, pageIndex: 1, copied, 1)])
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 1)
        XCTAssertEqual(document.pages[1].layers[0].elements.count, 1)
        _ = history.undo(document)
        XCTAssertEqual(document.pages[1].layers[0].elements.count, 0)
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 1)
    }

    func testGivesAJpegImageABox() throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x10, 0x00, 0x20, 0x01, 0x00, 0x00, 0xFF, 0xD9])
        let jpegBox = try XCTUnwrap(jpegSize(jpeg))
        XCTAssertEqual(jpegBox.w, 32)
        XCTAssertEqual(jpegBox.h, 16)
        let image = ImageBox(
            kind: .image,
            matrix: Matrix(xx: 1, yx: 0, xy: 0, yy: 1, x: 10, y: 20),
            legacy: nil,
            payload: PayloadRef(XmlText(jpeg.base64EncodedString()))
        )
        XCTAssertEqual(imageBox(image), .some(Box(minX: 10, minY: 20, maxX: 42, maxY: 36)))
        let document = try loadModel(blank())
        _ = try insertElements(document, pageIndex: 0, elements: [.image(image)])
        XCTAssertEqual(
            indexesInRect(
                document.pages[0].layers[0].elements,
                Box(minX: 12, minY: 22, maxX: 30, maxY: 30),
                measure: measure
            ),
            [0]
        )
    }

    func testASelectionRectangleCatchesAFountainStrokeAtItsWidestPoint() {
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 4,
            points: [
                StrokePoint(x: 50, y: 100, z: 5.4),
                StrokePoint(x: 100, y: 100, z: 5.4),
                StrokePoint(x: 150, y: 100, z: -1),
            ]
        )
        let rect = Box(minX: 99, minY: 102.35, maxX: 101, maxY: 102.45)
        XCTAssertEqual(indexesInRect([.stroke(stroke)], rect, measure: measure), [0])
    }

    func testTurnsStrokePointsAboutThePivot() {
        let stroke = rotateStroke()
        guard case .stroke(let out)? = rotateElement(.stroke(stroke), 0, 0, .pi / 2) else { return XCTFail() }
        expectClose(out.points[0].x, 0)
        expectClose(out.points[0].y, 10)
        XCTAssertEqual(stroke.points[0].x, 10)
    }

    func testTurnsAnImagesMatrixAndKeepsItsSize() {
        let image = ImageBox(
            kind: .image,
            matrix: Matrix(xx: 2, yx: 0, xy: 0, yy: 2, x: 0, y: 0),
            legacy: nil,
            payload: PayloadRef(XmlText(""))
        )
        guard case .image(let out)? = rotateElement(.image(image), 0, 0, .pi / 2) else { return XCTFail() }
        XCTAssertTrue(isRotatedImage(.image(out)))
        expectClose(out.matrix!.yx, 2)
        expectClose(out.matrix!.xy, -2)
        guard case .image(let back)? = rotateElement(.image(out), 0, 0, -.pi / 2) else { return XCTFail() }
        XCTAssertFalse(isRotatedImage(.image(back)))
        expectClose(back.matrix!.xx, 2)
    }

    func testTurnsALegacyFrameImageOnceItsSizeIsKnown() {
        let image = ImageBox(
            kind: .image,
            matrix: nil,
            legacy: LegacyFrame(left: 10, top: 10, right: 30, bottom: 20, naturalWidth: 20, naturalHeight: 10),
            payload: PayloadRef(XmlText(""))
        )
        guard case .image(let out)? = rotateElement(.image(image), 20, 15, .pi) else { return XCTFail() }
        expectClose(out.matrix!.xx, -1)
        expectClose(out.matrix!.x, 30)
        expectClose(out.matrix!.y, 20)
    }

    func testTurnsTextThroughItsMatrix() {
        let label = text(5, 0, "hi")
        guard case .text(let out)? = rotateElement(.text(label), 0, 0, .pi / 2) else { return XCTFail() }
        expectClose(out.matrix.x, 0)
        expectClose(out.matrix.y, 5)
    }

    func testScalesARotatedImageAboutAFixedCorner() {
        let image = ImageBox(
            kind: .image,
            matrix: Matrix(xx: 0, yx: 1, xy: -1, yy: 0, x: 10, y: 10),
            legacy: nil,
            payload: PayloadRef(XmlText(""))
        )
        guard case .image(let out)? = transformElement(.image(image), scaleAbout(10, 10, 2)) else { return XCTFail() }
        expectClose(out.matrix!.yx, 2)
        expectClose(out.matrix!.x, 10)
    }

    func testScalesPressureWidthsWithTheStrokeWidth() {
        let pressed = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [
                StrokePoint(x: 0, y: 0, z: 1),
                StrokePoint(x: 1, y: 0, z: 3),
                StrokePoint(x: 2, y: 0, z: -1),
            ]
        )
        guard case .stroke(let out)? = setStrokeWidth(.stroke(pressed), 4) else { return XCTFail() }
        XCTAssertEqual(out.width, 4)
        XCTAssertEqual(out.points.map(\.z), [2, 6, -1])
    }

    func testSetsTextSizeAndIgnoresStrokes() {
        guard case .text(let out)? = setTextSize(.text(text(0, 0, "a")), 20) else { return XCTFail() }
        XCTAssertEqual(out.size, 20)
        XCTAssertNil(setTextSize(.stroke(pen(0, 0, 1, 0)), 20))
    }

    func testScalingAStrokeByTwoDoublesItsBoxAndWidths() {
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 10, y: 10, z: 1), StrokePoint(x: 30, y: 20, z: 3)]
        )
        let before = strokeBox(stroke)!
        guard case .stroke(let scaled)? = scaleElement(.stroke(stroke), 2, 2, before.minX, before.minY) else {
            return XCTFail()
        }
        let after = strokeBox(scaled)!
        expectClose(after.maxX - after.minX, 2 * (before.maxX - before.minX))
        expectClose(after.maxY - after.minY, 2 * (before.maxY - before.minY))
        expectClose(after.minX, before.minX)
        expectClose(after.minY, before.minY)
        XCTAssertEqual(scaled.width, 4)
        XCTAssertEqual(scaled.points.map(\.z), [2, 6])
        XCTAssertEqual(stroke.points[0], StrokePoint(x: 10, y: 10, z: 1))
    }

    func testCanKeepTheLineWidth() {
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 3,
            points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 10, y: 0, z: -1)]
        )
        guard case .stroke(let scaled)? = scaleElement(
            .stroke(stroke), 2, 2, 0, 0, options: ScaleOptions(keepWidth: true)
        ) else { return XCTFail() }
        XCTAssertEqual(scaled.width, 3)
        XCTAssertEqual(scaled.points[1].x, 20)
    }

    func testStretchesAStrokeWithTheGeometricMeanWidth() {
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 10, y: 10, z: -1)]
        )
        guard case .stroke(let scaled)? = scaleElement(.stroke(stroke), 4, 1, 0, 0) else { return XCTFail() }
        XCTAssertEqual(scaled.points[1].x, 40)
        XCTAssertEqual(scaled.points[1].y, 10)
        XCTAssertEqual(scaled.points[1].z, -1)
        expectClose(scaled.width, 4)
    }

    func testScalingTextEvenlyScalesItsSize() {
        let label = text(20, 30, "Hello")
        guard case .text(let even)? = scaleElement(.text(label), 2, 2, 10, 10) else { return XCTFail() }
        XCTAssertEqual(even.size, 24)
        XCTAssertEqual(even.matrix.x, 30)
        XCTAssertEqual(even.matrix.y, 50)
        let before = elementBox(.text(label), measure: scaleMeasure)!
        let after = elementBox(.text(even), measure: scaleMeasure)!
        expectClose(after.maxX - after.minX, 2 * (before.maxX - before.minX))
        guard case .text(let stretched)? = scaleElement(.text(label), 3, 1, 10, 10) else { return XCTFail() }
        XCTAssertEqual(stretched.size, 12)
        XCTAssertEqual(stretched.matrix.x, 40)
    }

    func testASideStretchWidensAWrappedBox() {
        let wrapped = TextBox(
            kind: .text,
            font: "Sans",
            size: 12,
            color: black,
            matrix: .translation(x: 20, y: 30),
            text: "the quick brown fox",
            wrap: 100
        )
        guard case .text(let wider)? = scaleElement(.text(wrapped), 1.5, 1, 20, 30) else { return XCTFail() }
        expectClose(wider.wrap ?? -1, 150)
        XCTAssertEqual(wider.size, 12)
        let baked = text(20, 30, "the quick\nbrown fox")
        guard case .text(let stretched)? = scaleElement(.text(baked), 1.5, 1, 20, 30) else { return XCTFail() }
        XCTAssertEqual(stretched.text, "the quick\nbrown fox")
        XCTAssertNil(stretched.wrap)
    }

    func testScalesAnImageFrameAndALatexFrame() {
        let image = ImageBox(
            kind: .image,
            matrix: nil,
            legacy: LegacyFrame(left: 10, top: 10, right: 50, bottom: 30, naturalWidth: 40, naturalHeight: 20),
            payload: PayloadRef(XmlText(""))
        )
        guard case .image(let scaled)? = scaleElement(.image(image), 2, 2, 10, 10) else { return XCTFail() }
        XCTAssertEqual(elementBox(.image(scaled), measure: scaleMeasure), .some(Box(minX: 10, minY: 10, maxX: 90, maxY: 50)))
        let png = Data([
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52,
            0, 0, 0, 40, 0, 0, 0, 20, 8, 6, 0, 0, 0,
        ])
        let tex = texImage("x^2", 0, 0, 40, 20, png, naturalW: 40, naturalH: 20)
        guard case .image(let scaledTex)? = scaleElement(.image(tex), 1.5, 1.5, 0, 0) else { return XCTFail() }
        let box = elementBox(.image(scaledTex), measure: scaleMeasure)!
        expectClose(box.maxX - box.minX, 60)
        expectClose(box.maxY - box.minY, 30)
    }

    func testRefusesAZeroOrNegativeScale() {
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 1, y: 1, z: -1)]
        )
        XCTAssertNil(scaleElement(.stroke(stroke), 0, 1, 0, 0))
        XCTAssertNil(scaleElement(.stroke(stroke), -1, 1, 0, 0))
    }

    func testScaleSelectionIsOneUndoStep() throws {
        let document = try loadModel(blank())
        let history = History()
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 10, y: 10, z: -1), StrokePoint(x: 20, y: 20, z: -1)]
        )
        let label = TextBox(
            kind: .text, font: "Sans", size: 10, color: black,
            matrix: .translation(x: 40, y: 40), text: "Hi"
        )
        history.push([try insertElements(document, pageIndex: 0, elements: [.stroke(stroke), .text(label)])])
        let edits = try scaleSelection(
            document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0, 1]), 2, 2, 0, 0
        )
        history.push(edits)
        let layer = document.pages[0].layers[0]
        guard case .stroke(let scaled) = layer.elements[0] else { return XCTFail() }
        XCTAssertEqual(scaled.points[1], StrokePoint(x: 40, y: 40, z: -1))
        guard case .text(let bigger) = layer.elements[1] else { return XCTFail() }
        XCTAssertEqual(bigger.size, 20)
        _ = history.undo(document)
        if case .stroke(let same) = layer.elements[0] { XCTAssertTrue(same === stroke) } else { XCTFail() }
        if case .text(let same) = layer.elements[1] { XCTAssertTrue(same === label) } else { XCTFail() }
        _ = history.redo(document)
        guard case .text(let again) = layer.elements[1] else { return XCTFail() }
        XCTAssertEqual(again.size, 20)
    }

    func testAResizedStrokeSavesAsAPlainStroke() throws {
        let document = try loadModel(blank())
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 1,
            points: [StrokePoint(x: 10, y: 10, z: 1), StrokePoint(x: 20, y: 20, z: 2)]
        )
        _ = try insertElements(document, pageIndex: 0, elements: [.stroke(stroke)])
        _ = try scaleSelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0]), 3, 3, 0, 0)
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains("width=\"3 3\""))
        XCTAssertFalse(saved.contains("matrix"))
        guard let start = saved.range(of: "<stroke "),
              let open = saved.range(of: ">", range: start.lowerBound..<saved.endIndex),
              let close = saved.range(of: "</stroke>", range: open.upperBound..<saved.endIndex) else {
            return XCTFail("stroke tag")
        }
        let body = saved[open.upperBound..<close.lowerBound].split(whereSeparator: { $0 == " " || $0 == "\n" })
        XCTAssertEqual(body.compactMap { Double(String($0)) }, [30, 30, 60, 60])
    }

    func testMovesASelectionToAnotherPageInOneUndoStep() throws {
        let document = try loadModel(twoPages())
        let history = History()
        let a = pair(10, 10, 20, 20)
        let b = pair(50, 50, 60, 60)
        let c = pair(90, 90, 95, 95)
        history.push([try insertElements(document, pageIndex: 0, elements: [.stroke(a), .stroke(b), .stroke(c)])])
        let moved = try moveSelectionToPage(
            document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0, 2]), 1, 5, -5
        )
        history.push(moved.edits)
        let src = document.pages[0].layers[0].elements
        let dst = document.pages[1].layers[0].elements
        XCTAssertEqual(src.count, 1)
        if case .stroke(let kept) = src[0] { XCTAssertTrue(kept === b) } else { XCTFail() }
        XCTAssertEqual(dst.count, 2)
        guard case .stroke(let first) = dst[0], case .stroke(let second) = dst[1] else { return XCTFail() }
        XCTAssertEqual(first.points[0], StrokePoint(x: 15, y: 5, z: -1))
        XCTAssertEqual(second.points[0], StrokePoint(x: 95, y: 85, z: -1))
        XCTAssertEqual(moved.selection, .some(Selection(pageIndex: 1, layerIndex: 0, indexes: [0, 1])))
        let pages = xmlText(document).components(separatedBy: "<page ")
        XCTAssertEqual(pages[1].components(separatedBy: "<stroke ").count - 1, 1)
        XCTAssertEqual(pages[2].components(separatedBy: "<stroke ").count - 1, 2)
        _ = history.undo(document)
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 3)
        if case .stroke(let same) = document.pages[0].layers[0].elements[0] { XCTAssertTrue(same === a) }
        XCTAssertTrue(document.pages[1].layers[0].elements.isEmpty)
        let back = xmlText(document).components(separatedBy: "<page ")
        XCTAssertEqual(back[1].components(separatedBy: "<stroke ").count - 1, 3)
        XCTAssertFalse(back[2].contains("<stroke "))
    }

    func testDuplicatesOnTheSameLayer() throws {
        let document = try loadModel(blank())
        _ = try insertElements(document, pageIndex: 0, elements: [
            .stroke(pair(10, 10, 20, 20)),
            .stroke(pair(30, 30, 40, 40)),
        ])
        let made = try XCTUnwrap(duplicateSelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [1])))
        let layer = document.pages[0].layers[0]
        XCTAssertEqual(layer.elements.count, 3)
        guard case .stroke(let copy) = layer.elements[2] else { return XCTFail() }
        XCTAssertEqual(copy.points[0], StrokePoint(x: 30 + pasteNudge, y: 30 + pasteNudge, z: -1))
        XCTAssertEqual(made.selection.indexes, [2])
    }

    func testAFountainStrokesBoxIsPaddedByItsWidestPoint() {
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 1,
            points: [
                StrokePoint(x: 10, y: 10, z: 0.5),
                StrokePoint(x: 50, y: 10, z: 4),
                StrokePoint(x: 90, y: 10, z: 0.5),
            ]
        )
        let box = strokeBox(stroke)!
        XCTAssertEqual(box.minX, 8)
        XCTAssertEqual(box.maxX, 92)
        XCTAssertEqual(box.minY, 8)
    }

    func testATapPicksAStrokeNearItsInk() {
        let loop = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [
                StrokePoint(x: 0, y: 0, z: -1),
                StrokePoint(x: 100, y: 0, z: -1),
                StrokePoint(x: 100, y: 100, z: -1),
                StrokePoint(x: 0, y: 100, z: -1),
                StrokePoint(x: 0, y: 0, z: -1),
            ]
        )
        let label = text(140, 140, "Hi")
        let elements: [Element] = [.stroke(loop), .text(label)]
        XCTAssertEqual(tapTarget(elements, 50, 50, measure: scaleMeasure, slop: 4), -1)
        XCTAssertEqual(tapTarget(elements, 50, 3, measure: scaleMeasure, slop: 4), 0)
        XCTAssertEqual(tapTarget(elements, 145, 145, measure: scaleMeasure, slop: 4), 1)
    }

    func testMovingAnImageKeepsItsAttachment() throws {
        let document = try loadModel("""
        <?xml version="1.0" standalone="no"?>
        <xournal fileversion="4"><page width="200" height="200"><layer>
        <image left="10" top="20" right="40" bottom="50"><attachment path="pic.png"/></image>
        </layer></page></xournal>
        """)
        _ = try moveSelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0]), 5, -2)
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains("<attachment path=\"pic.png\"/>"))
        XCTAssertTrue(saved.contains("left=\"15\""))
        XCTAssertTrue(saved.contains("top=\"18\""))
        XCTAssertTrue(saved.contains("right=\"45\""))
        XCTAssertTrue(saved.contains("bottom=\"48\""))
        guard case .image(let image) = document.pages[0].layers[0].elements[0] else { return XCTFail() }
        XCTAssertEqual(image.attachment, "pic.png")
    }

    func testRotatedTextWritesMatrixAndLegacyXY() {
        let node = textToNode(TextBox(
            kind: .text,
            font: "Sans",
            size: 12,
            color: black,
            matrix: Matrix(xx: 0, yx: 1, xy: -1, yy: 0, x: 5, y: 6),
            text: "B"
        ))
        XCTAssertEqual(node.value(forAttribute: "matrix"), "0 1 -1 0 5 6")
        XCTAssertEqual(node.value(forAttribute: "x"), "5")
        XCTAssertEqual(node.value(forAttribute: "y"), "6")
        XCTAssertEqual(node.value(forAttribute: "size"), "12")
        let plain = textToNode(text(10, 20, "Hi"))
        XCTAssertNil(plain.value(forAttribute: "matrix"))
        XCTAssertEqual(plain.value(forAttribute: "x"), "10")
        XCTAssertEqual(plain.value(forAttribute: "y"), "20")
    }

    func testAMissOverTwoThousandStrokesReadsNoPoints() {
        var elements: [Element] = []
        elements.reserveCapacity(2000)
        for i in 0..<2000 {
            let x = Double((i % 40) * 40)
            let y = Double((i / 40) * 30)
            elements.append(.stroke(Stroke(
                tool: "pen",
                color: black,
                width: 1,
                points: [StrokePoint(x: x, y: y, z: -1), StrokePoint(x: x + 20, y: y, z: -1)]
            )))
        }
        #if DEBUG
        hitPointWalks = 0
        #endif
        let far = Box(minX: 10_000, minY: 10_000, maxX: 10_040, maxY: 10_040)
        XCTAssertTrue(indexesInRect(elements, far, measure: measure).isEmpty)
        let lasso = [Pt(x: 10_000, y: 10_000), Pt(x: 10_080, y: 10_000), Pt(x: 10_040, y: 10_080)]
        XCTAssertTrue(indexesInLasso(elements, lasso, measure: measure).isEmpty)
        #if DEBUG
        XCTAssertEqual(hitPointWalks, 0)
        #endif
    }

    func testDuplicateIndexesMoveAnElementOnce() throws {
        let document = try loadModel(blank())
        _ = try insertStroke(document, pageIndex: 0, stroke: pen(0, 0, 30, 0))
        _ = try moveSelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0, 0]), 5, 0)
        guard case .stroke(let stroke) = document.pages[0].layers[0].elements[0] else { return XCTFail("stroke") }
        XCTAssertEqual(stroke.points[0].x, 5)
        XCTAssertEqual(stroke.points[1].x, 35)
    }

    func testFourQuarterTurnsRestoreTheXYForm() throws {
        let document = try loadModel(blank())
        _ = try insertElements(document, pageIndex: 0, elements: [.text(text(20, 30, "Hello"))])
        let selection = Selection(pageIndex: 0, layerIndex: 0, indexes: [0])
        for _ in 0..<4 {
            _ = try rotateSelection(document, selection, 0, 0, .pi / 2)
        }
        guard case .text(let back) = document.pages[0].layers[0].elements[0] else { return XCTFail("text") }
        let node = textToNode(back)
        XCTAssertNil(node.value(forAttribute: "matrix"))
        XCTAssertNotNil(node.value(forAttribute: "x"))
        XCTAssertNotNil(node.value(forAttribute: "y"))
    }
}

private func blank() -> String {
    """
    <?xml version="1.0" standalone="no"?>
    <xournal fileversion="4"><page width="200" height="200"><layer></layer></page></xournal>
    """
}

private func twoPages() -> String {
    let page = "<page width=\"200\" height=\"200\"><background type=\"solid\" color=\"#ffffffff\" style=\"plain\"/><layer></layer></page>"
    return "<?xml version=\"1.0\" standalone=\"no\"?>\n<xournal fileversion=\"4\">\(page)\(page)</xournal>"
}

private func text(
    _ x: Double,
    _ y: Double,
    _ body: String,
    size: Double = 12,
    color: Rgba = black
) -> TextBox {
    TextBox(
        kind: .text,
        font: "Sans",
        size: size,
        color: color,
        matrix: .translation(x: x, y: y),
        text: body
    )
}

private func pen(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Stroke {
    Stroke(
        tool: "pen",
        color: black,
        width: 2,
        points: [StrokePoint(x: x1, y: y1, z: -1), StrokePoint(x: x2, y: y2, z: -1)]
    )
}

private func pair(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Stroke {
    pen(x1, y1, x2, y2)
}

private func rotateStroke() -> Stroke {
    Stroke(
        tool: "pen",
        color: black,
        width: 1,
        points: [StrokePoint(x: 10, y: 0, z: -1), StrokePoint(x: 20, y: 0, z: -1)]
    )
}

private func texImage(
    _ latex: String,
    _ left: Double,
    _ top: Double,
    _ width: Double,
    _ height: Double,
    _ png: Data,
    naturalW: Double? = nil,
    naturalH: Double? = nil
) -> ImageBox {
    ImageBox(
        kind: .teximage,
        matrix: nil,
        legacy: LegacyFrame(
            left: left,
            top: top,
            right: left + width,
            bottom: top + height,
            naturalWidth: naturalW ?? width,
            naturalHeight: naturalH ?? height
        ),
        payload: PayloadRef(XmlText(png.base64EncodedString())),
        latex: latex
    )
}
