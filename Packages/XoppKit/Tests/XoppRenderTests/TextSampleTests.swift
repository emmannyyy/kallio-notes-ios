import ImageIO
import XCTest
import XoppCore
@testable import XoppRender

/// A plain-page sample for `scripts/xournalpp-check.sh`, plus the ink origin our painter uses.
final class TextSampleTests: XCTestCase {
    func testHelloThereSitsOnTheBoxTop() throws {
        // Lined paper is fine: a margin column has the ruling and the text column is darker where the glyphs are.
        let document = try sampleDocument()
        let page = document.pages[0]
        let bitmap = try XCTUnwrap(BitmapContext(width: Int(page.width), height: Int(page.height)))
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
            scale: 1,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        let row = try XCTUnwrap(firstDarkerRow(bitmap, textX: 90, marginX: 8))
        // Box top is y = 120. The first baseline is ceil(ascender) below that, so the ink
        // starts within a point of the box top.
        XCTAssertGreaterThanOrEqual(row, 119)
        XCTAssertLessThanOrEqual(row, 123)

        let folder = URL(fileURLWithPath: "/tmp/xournal-m4g", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let xopp = folder.appendingPathComponent("text.xopp")
        try document.saver.write(document).write(to: xopp)
        let png = folder.appendingPathComponent("ours.png")
        guard let image = bitmap.makeImage() else { return XCTFail("no image") }
        try writePNG(image, to: png)
    }

    private func sampleDocument() throws -> XoppDocument {
        let document = blankLinedDocument()
        let element = try XCTUnwrap(placedText(
            x: 80, y: 120, text: "Hello\nthere", font: "Sans", size: 12, color: black
        ))
        _ = try insertElements(document, pageIndex: 0, elements: [element])
        return document
    }

    private func firstDarkerRow(_ bitmap: BitmapContext, textX: Int, marginX: Int) -> Int? {
        for y in 0..<bitmap.height {
            let ink = bitmap.pixel(x: textX, y: y)
            let paper = bitmap.pixel(x: marginX, y: y)
            let inkSum = Int(ink.r) + Int(ink.g) + Int(ink.b)
            let paperSum = Int(paper.r) + Int(paper.g) + Int(paper.b)
            if paperSum - inkSum > 80 { return y }
        }
        return nil
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw NSError(domain: "png", code: 1)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw NSError(domain: "png", code: 2) }
        try (data as Data).write(to: url)
    }
}
