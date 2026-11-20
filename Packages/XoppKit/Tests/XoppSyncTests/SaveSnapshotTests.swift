import XCTest
import XoppCore
@testable import XoppSync

final class SaveSnapshotTests: XCTestCase {
    func testUploadsTheExactBytesWrittenAndNotALaterTree() throws {
        let owner = "11111111-1111-4111-8111-111111111111"
        let id = "33333333-3333-4333-8333-0000000000cd"
        let sizes: [(width: Double, height: Double)] = [
            (595.275591, 841.889764),
            (595.275591, 841.889764),
            (595.275591, 841.889764),
            (612, 792),
            (612, 792),
            (595.275591, 841.889764),
        ]
        let document = documentFromPdf(filename: "paper.pdf", pages: sizes)
        let written = try encodeXopp(document.saver.xml(document))
        let sequencer = SaveSequencer()
        let ticket = sequencer.capture(bytes: written, generation: document.generation)
        let pdf = Data("%PDF-fake".utf8)
        let queued = buildCloudSave(
            xopp: ticket.bytes,
            generation: ticket.generation,
            sequence: ticket.sequence,
            pageCount: document.pages.count,
            pdf: pdf,
            pdfName: "paper.pdf",
            target: CloudSaveTarget(notebookId: id, baseVersion: 0, title: "paper", folderId: nil),
            now: "2026-11-18T00:00:00.000Z"
        )
        XCTAssertEqual(queued.xopp, written)
        XCTAssertEqual(queued.pdf, pdf)
        XCTAssertEqual(queued.pdfName, "paper.pdf")
        XCTAssertEqual(queued.pageCount, 6)
        XCTAssertEqual(queued.generation, document.generation)
        XCTAssertEqual(queued.sequence, ticket.sequence)

        let opened = try read(data: queued.xopp)
        XCTAssertEqual(opened.pages.map(\.width), document.pages.map(\.width))
        XCTAssertEqual(opened.pages.map(\.height), document.pages.map(\.height))

        _ = try insertStroke(document, pageIndex: 0, stroke: Stroke(
            tool: "pen", color: Rgba(r: 0, g: 0, b: 0), width: 1,
            points: [StrokePoint(x: 1, y: 1, z: -1), StrokePoint(x: 2, y: 2, z: -1)]
        ))
        let store = InMemoryStore()
        let drained = runQueuedSaves(store: store, queue: [queued], ownerId: owner, newId: { id }, onLine: true)
        XCTAssertNil(drained.error)
        XCTAssertTrue(drained.queue.isEmpty)
        XCTAssertEqual(store.notebooks[id]?.version, 1)
        let uploaded = try XCTUnwrap(store.files[try xoppObjectPath(ownerId: owner, notebookId: id, version: 1)])
        XCTAssertEqual(uploaded, queued.xopp)
        XCTAssertEqual(store.files[try pdfObjectPath(ownerId: owner, notebookId: id)], pdf)
        let again = try read(data: uploaded)
        XCTAssertTrue(again.pages[0].layers[0].elements.isEmpty)
        XCTAssertTrue(sequencer.land(ticket))
    }
}
