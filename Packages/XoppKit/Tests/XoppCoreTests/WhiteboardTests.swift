import Foundation
import XCTest
@testable import XoppCore

/// Port of xournal-web `src/edit/whiteboard.test.ts` (issue #30). Same numbers, so the
/// three apps grow, save and fit a whiteboard the same way.
final class WhiteboardTests: XCTestCase {
    private let blue = Rgba(r: 51, g: 51, b: 204)
    /// XoppCore has no CoreText; the render tests check the real measure.
    private let measure: TextMeasure = estimateTextBox

    private func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, width: Double = 1.41, z: Double = -1) -> Stroke {
        let points = (0...10).map { i in
            StrokePoint(x: x0 + (x1 - x0) * Double(i) / 10, y: y0 + (y1 - y0) * Double(i) / 10, z: z)
        }
        return Stroke(tool: "pen", color: blue, width: width, points: points)
    }

    private func view(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Box {
        Box(minX: x, minY: y, maxX: x + w, maxY: y + h)
    }

    /// Save the way the app does (`XoppWriter` trims, serialises, gzips), then open the bytes again.
    private func saveAndReopen(_ document: XoppDocument) throws -> (document: XoppDocument, xml: Data) {
        let bytes = try document.saver.write(document)
        let back = try read(data: bytes)
        return (back, serializeXml(back.xml))
    }

    // MARK: Document

    func testIsOnePlainPageMarkedByALayerXournalKeeps() throws {
        let doc = whiteboardDocument()
        XCTAssertTrue(doc.isWhiteboard)
        XCTAssertEqual(doc.pages.count, 1)
        XCTAssertEqual(doc.pages[0].width, Whiteboard.startWidth)
        XCTAssertEqual(doc.pages[0].height, Whiteboard.startHeight)
        guard case .solid(let color, let style, _) = doc.pages[0].background else {
            return XCTFail("expected a solid background")
        }
        XCTAssertEqual(color, white)
        XCTAssertEqual(style, "plain")
        XCTAssertEqual(doc.pages[0].layers.map(\.name), [Whiteboard.layerName])
        // No root attribute: the layer name is the only mark (it survives a desktop save).
        XCTAssertNil(doc.xml.root.value(forAttribute: "whiteboard"))
        let text = String(decoding: doc.saver.xml(doc), as: UTF8.self)
        XCTAssertTrue(text.contains("<layer name=\"Whiteboard\"/>"), text)
        // And it reads back as a whiteboard.
        XCTAssertTrue(try read(data: doc.saver.write(doc)).isWhiteboard)
    }

    func testIsNotConfusedWithOrdinaryNotebooks() throws {
        XCTAssertFalse(blankLinedDocument().isWhiteboard)
        let page = whiteboardDocument().pages[0]
        XCTAssertFalse(Whiteboard.isWhiteboard([page, page]))
        let pdf = Page(
            width: page.width,
            height: page.height,
            background: .pdf(pageIndex: 0, filename: "a.pdf", domain: "absolute"),
            layers: page.layers,
            node: page.node
        )
        XCTAssertFalse(Whiteboard.isWhiteboard([pdf]))
        // Renaming the layer turns it back into an ordinary notebook.
        let renamed = whiteboardDocument()
        renamed.pages[0].layers[0].name = "Layer 1"
        XCTAssertFalse(renamed.isWhiteboard)
    }

    func testStaysAWhiteboardWhenALayerIsAddedAboveOrBelow() throws {
        let doc = whiteboardDocument()
        _ = try addLayer(doc, pageIndex: 0, placement: .below)
        _ = try addLayer(doc, pageIndex: 0, placement: .above)
        XCTAssertEqual(doc.pages[0].layers.count, 3)
        XCTAssertTrue(doc.isWhiteboard)
    }

    // MARK: Growth

    func testDoesNotGrowWhileThereIsHalfAViewOfRoom() {
        XCTAssertNil(Whiteboard.roomFor(pageWidth: 1600, pageHeight: 1200, view: view(0, 0, 1000, 700)))
        XCTAssertNil(Whiteboard.roomFor(pageWidth: 1600, pageHeight: 1200, view: view(100, 150, 1000, 700)))
    }

    func testGrowsRightInWholeChunksAndLeavesTheHeight() throws {
        let next = try XCTUnwrap(Whiteboard.roomFor(pageWidth: 1600, pageHeight: 1200, view: view(400, 0, 1000, 700)))
        XCTAssertEqual(next.height, 1200)
        XCTAssertEqual(next.width.truncatingRemainder(dividingBy: Whiteboard.chunk), 0)
        XCTAssertGreaterThanOrEqual(next.width, 400 + 1000 + 1000 * Whiteboard.high)
        XCTAssertNil(Whiteboard.roomFor(pageWidth: next.width, pageHeight: next.height, view: view(400, 0, 1000, 700)))
    }

    func testGrowsDownWhenTheViewNearsTheBottom() throws {
        let next = try XCTUnwrap(Whiteboard.roomFor(pageWidth: 1600, pageHeight: 1200, view: view(0, 600, 1000, 700)))
        XCTAssertEqual(next.width, 1600)
        XCTAssertGreaterThanOrEqual(next.height, 600 + 700 + 700 * Whiteboard.high)
    }

    func testFollowsALongPanAndKeepsRoomPastTheViewAtEveryStep() {
        var width = Whiteboard.startWidth
        var height = Whiteboard.startHeight
        var grows = 0
        for x in stride(from: 0.0, through: 20_000, by: 150) {
            let v = view(x, x / 2, 1000, 700)
            if let next = Whiteboard.roomFor(pageWidth: width, pageHeight: height, view: v) {
                XCTAssertGreaterThanOrEqual(next.width, width)
                XCTAssertGreaterThanOrEqual(next.height, height)
                width = next.width
                height = next.height
                grows += 1
            }
            XCTAssertGreaterThanOrEqual(width, v.maxX + 1000 * Whiteboard.low)
            XCTAssertGreaterThanOrEqual(height, v.maxY + 700 * Whiteboard.low)
        }
        XCTAssertLessThan(grows, 40, "grows in chunks, not on every scroll step")
        XCTAssertGreaterThan(width, 21_000)
    }

    func testZoomingOutGrowsThePageToHoldTheBiggerView() throws {
        let v = view(0, 0, 1000 / Whiteboard.minZoom, 700 / Whiteboard.minZoom)
        let next = try XCTUnwrap(Whiteboard.roomFor(pageWidth: 1600, pageHeight: 1200, view: v))
        XCTAssertGreaterThanOrEqual(next.width, 10_000 * (1 + Whiteboard.low))
        XCTAssertGreaterThanOrEqual(next.height, 7_000 * (1 + Whiteboard.low))
    }

    func testGrowingIsNotAnEditAndNeverShrinks() {
        let doc = whiteboardDocument()
        let page = doc.pages[0]
        let revision = page.revision
        page.growOpenSize(width: 6000, height: 5000)
        page.growOpenSize(width: 2000, height: 2000)
        XCTAssertEqual(page.width, 6000)
        XCTAssertEqual(page.height, 5000)
        XCTAssertEqual(page.revision, revision, "tiles stay valid: growing bumps no revision")
        XCTAssertEqual(page.node.value(forAttribute: "width"), "1600", "the file's size changes only at save")
    }

    // MARK: Content size and saving

    func testAnEmptyBoardSavesAtTheStartSize() throws {
        let doc = whiteboardDocument()
        doc.pages[0].growOpenSize(width: 9000, height: 7000)
        XCTAssertNil(Whiteboard.contentBounds(doc.pages[0], measure: measure))
        let size = Whiteboard.savedSize(doc.pages[0], measure: measure)
        XCTAssertEqual(size.width, Whiteboard.startWidth)
        XCTAssertEqual(size.height, Whiteboard.startHeight)
        let back = try saveAndReopen(doc).document
        XCTAssertEqual(back.pages[0].width, 1600)
        XCTAssertEqual(back.pages[0].height, 1200)
    }

    func testSavesAtContentPlusMarginNotTheGrownSize() throws {
        let doc = whiteboardDocument()
        let page = doc.pages[0]
        page.growOpenSize(width: 12_000, height: 9_000)
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(100, 100, 300, 120))
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(5000, 4000, 5400, 4300, width: 2))
        let size = Whiteboard.savedSize(page, measure: measure)
        XCTAssertGreaterThanOrEqual(size.width, 5400 + Whiteboard.pad)
        XCTAssertLessThan(size.width, 5400 + Whiteboard.pad + 10)
        XCTAssertGreaterThanOrEqual(size.height, 4300 + Whiteboard.pad)
        XCTAssertLessThan(size.height, 4300 + Whiteboard.pad + 10)
        XCTAssertEqual(page.width, 12_000, "the open page keeps its size")
    }

    func testCountsTextBoxesAndPressureWidth() throws {
        let doc = whiteboardDocument()
        _ = try insertElements(
            doc,
            pageIndex: 0,
            elements: [createText(x: 3000, y: 2500, text: "A mind map node", font: "Sans", size: 24, color: blue)]
        )
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(100, 2000, 200, 2000, width: 4, z: 30))
        let b = try XCTUnwrap(Whiteboard.contentBounds(doc.pages[0], measure: measure))
        XCTAssertGreaterThan(b.maxX, 3000 + 24 * 3)
        XCTAssertGreaterThan(b.maxY, 2500 + 24)
        XCTAssertLessThan(b.minY, 2000 - 15)
    }

    func testRoundTripFarAwayGrowSaveReopen() throws {
        let doc = whiteboardDocument()
        let page = doc.pages[0]
        // The view wandered far right and down, then drew there and back home.
        let grown = try XCTUnwrap(Whiteboard.roomFor(pageWidth: page.width, pageHeight: page.height, view: view(6000, 5000, 1200, 800)))
        page.growOpenSize(width: grown.width, height: grown.height)
        let history = History()
        history.push([try insertStroke(doc, pageIndex: 0, stroke: line(50, 60, 400, 80))])
        history.push([try insertStroke(doc, pageIndex: 0, stroke: line(6200, 5300, 6800, 5600, width: 2.26))])
        history.push([try insertElements(
            doc,
            pageIndex: 0,
            elements: [createText(x: 6300, y: 5100, text: "far idea", font: "Sans", size: 18, color: blue)]
        )])

        let (back, xml) = try saveAndReopen(doc)
        XCTAssertTrue(back.isWhiteboard)
        let p = back.pages[0]
        XCTAssertGreaterThanOrEqual(p.width, 6800 + Whiteboard.pad)
        XCTAssertLessThan(p.width, grown.width)
        XCTAssertGreaterThanOrEqual(p.height, 5600 + Whiteboard.pad)
        XCTAssertLessThan(p.height, grown.height)
        let strokes = p.layers.flatMap(\.elements).compactMap { element -> Stroke? in
            if case .stroke(let s) = element { return s }
            return nil
        }
        XCTAssertEqual(strokes.count, 2)
        XCTAssertEqual(strokes[1].points.first?.x, 6200)
        XCTAssertEqual(strokes[1].points.first?.y, 5300)
        XCTAssertEqual(strokes[1].points.last?.x, 6800)
        XCTAssertEqual(strokes[1].points.last?.y, 5600)
        XCTAssertTrue(p.layers.flatMap(\.elements).contains { element in
            if case .text(let t) = element { return t.text == "far idea" }
            return false
        })
        // Every element of the open model is in the file, in order.
        XCTAssertEqual(
            p.layers.map { serializeElement($0.node) },
            page.layers.map { serializeElement($0.node) }
        )
        // The open page kept its grown size.
        XCTAssertEqual(page.width, grown.width)
        // A second save of the reopened file writes the same XML (stable).
        let again = try saveAndReopen(back)
        XCTAssertEqual(again.xml, xml)
    }

    func testWritesWholePointSizesIntoTheXml() throws {
        let doc = whiteboardDocument()
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(1900, 1500, 2010.37, 1600.2))
        let text = String(decoding: doc.saver.xml(doc), as: UTF8.self)
        let width = try XCTUnwrap(doc.pages[0].node.value(forAttribute: "width"))
        let height = try XCTUnwrap(doc.pages[0].node.value(forAttribute: "height"))
        XCTAssertNotNil(Int(width), width)
        XCTAssertGreaterThanOrEqual(Double(height) ?? 0, 1600 + Whiteboard.pad)
        XCTAssertTrue(text.contains("<layer name=\"Whiteboard\">"))
        XCTAssertTrue(text.contains("<page width=\"\(width)\" height=\"\(height)\">"))
    }

    func testCachedPageBytesFollowTheSavedSize() throws {
        // The saved size changes the page node without a revision bump; the writer must not
        // hand back the old bytes.
        let doc = whiteboardDocument()
        _ = doc.saver.xml(doc)
        doc.pages[0].node.attrs = doc.pages[0].node.attrs.map { attr in
            attr.name == "width" ? XmlAttr(name: "width", value: "9000") : attr
        }
        let text = String(decoding: doc.saver.xml(doc), as: UTF8.self)
        XCTAssertTrue(text.contains("<page width=\"1600\""), text)
    }

    func testLeavesOrdinaryNotebooksAlone() {
        let doc = blankLinedDocument()
        let before = serializeXml(doc.xml)
        XCTAssertFalse(Whiteboard.prepareForSave(doc, measure: measure))
        XCTAssertEqual(serializeXml(doc.xml), before)
        let pages = Whiteboard.pagesForExport(doc, measure: measure)
        XCTAssertTrue(pages.count == doc.pages.count && zip(pages, doc.pages).allSatisfy { $0 === $1 })
    }

    func testExportsOnePageTheSavedSizeWithoutTouchingTheOpenPage() throws {
        let doc = whiteboardDocument()
        let page = doc.pages[0]
        page.growOpenSize(width: 20_000, height: 15_000)
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(2500, 1800, 2600, 1900))
        let out = Whiteboard.pagesForExport(doc, measure: measure)
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out[0].width, Whiteboard.savedSize(page, measure: measure).width)
        XCTAssertEqual(out[0].height, Whiteboard.savedSize(page, measure: measure).height)
        XCTAssertTrue(out[0].layers.first === page.layers.first)
        XCTAssertEqual(page.width, 20_000)
    }

    // MARK: Fit to content

    func testFitFramesEverythingDrawnCentred() throws {
        let doc = whiteboardDocument()
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(1000, 1000, 5000, 3000))
        let fit = Whiteboard.fitContent(doc.pages[0], measure: measure, viewWidth: 1000, viewHeight: 800)
        XCTAssertGreaterThanOrEqual(fit.zoom, Whiteboard.minZoom)
        XCTAssertLessThanOrEqual(fit.zoom * 4000, 1000)
        XCTAssertEqual(fit.centerX, 3000, accuracy: 0.5)
        XCTAssertEqual(fit.centerY, 2000, accuracy: 0.5)
    }

    func testFitStopsAt200PercentAndFramesTheStartAreaOfAnEmptyBoard() throws {
        let doc = whiteboardDocument()
        XCTAssertEqual(
            Whiteboard.fitContent(doc.pages[0], measure: measure, viewWidth: 1000, viewHeight: 800).centerX,
            Whiteboard.startWidth / 2
        )
        _ = try insertStroke(doc, pageIndex: 0, stroke: line(100, 100, 110, 105))
        XCTAssertEqual(Whiteboard.fitContent(doc.pages[0], measure: measure, viewWidth: 1000, viewHeight: 800).zoom, 2)
    }
}
