import CoreGraphics
import Foundation
import ImageIO
import XCTest
import XoppCore
@testable import XoppRender

/// Whole-page renders of the generated fixtures against the PNGs in `Fixtures/kallio/<id>/ref`.
/// The references are Kallio Notes' own renders (`FixtureGenerator` writes them), so this is a
/// regression check. Regenerate them only when a change to the drawing is meant.
final class FixtureRenderTests: XCTestCase {
    private let fixtures: [(id: String, pages: Int)] = [
        ("images-v4", 1), ("images-v5", 1), ("latex-multiline", 1), ("latex-v4", 1), ("latex-v5", 1),
        ("layers", 1), ("links", 1), ("pages", 10), ("relative-paths", 2), ("strokes", 1),
        ("text-v4", 1), ("text-v5", 1),
    ]

    /// At most 0.1 % of pixels may be more than 8 levels off, and none more than 32.
    private let softLevels = 8
    private let softShare = 0.001
    private let hardLevels = 32

    func testFixturesMatchTheReference() throws {
        let folders = try FileManager.default.contentsOfDirectory(atPath: fixturesRoot().path)
            .filter { !$0.hasPrefix(".") }
        XCTAssertEqual(folders.sorted(), fixtures.map(\.id), "a fixture folder is not covered")
        try forEachReferencePage { label, page, ours, reference, _ in
            let difference = compare(ours, reference)
            if difference.share > softShare || difference.worst > hardLevels {
                try writeDiff(ours, name: label)
            }
            XCTAssertLessThanOrEqual(difference.share, softShare, "\(label) share of pixels off by more than \(softLevels)")
            XCTAssertLessThanOrEqual(difference.worst, hardLevels, "\(label) worst channel difference")
        }
    }

    /// The tolerance is only worth something if losing the ink breaks it.
    func testBlankPaperDoesNotMatchTheReference() throws {
        var checked = 0
        try forEachReferencePage { label, page, _, reference, folder in
            guard page.layers.contains(where: { !$0.elements.isEmpty }) else { return }
            let paperPage = Page(
                width: page.width,
                height: page.height,
                background: page.background,
                layers: [],
                node: page.node
            )
            let paper = try render(paperPage, in: folder)
            let difference = compare(paper, reference)
            XCTAssertGreaterThan(difference.worst, hardLevels, label)
            checked += 1
        }
        // Every page but the empty second page of `relative-paths`.
        XCTAssertEqual(checked, 21)
    }

    func testImagePayloadIsDecodedOnce() throws {
        for id in ["images-v4", "latex-v4"] {
            let page = try loadDocument(id).pages[0]
            let cache = ImageCache()
            _ = try render(page, cache: cache, assets: PdfAssetBag())
            _ = try render(page, cache: cache, assets: PdfAssetBag())
            XCTAssertEqual(cache.decodes, 1, id)
        }
    }

    /// The last page's paper is the apricot sidecar picture, stretched over the page.
    func testPixmapPageDrawsTheSidecar() throws {
        let document = try loadDocument("pages")
        let bitmap = try render(document.pages[9], in: fixturesRoot().appendingPathComponent("pages"))
        let corner = bitmap.pixel(x: 2, y: 2)
        XCTAssertEqual(Double(corner.r), 244, accuracy: 6)
        XCTAssertEqual(Double(corner.g), 176, accuracy: 6)
        XCTAssertEqual(Double(corner.b), 122, accuracy: 6)
    }

    func testLatexTextKeepsLiteralNewlines() throws {
        let document = try loadDocument("latex-multiline")
        let sources: [String] = document.pages[0].layers.flatMap { layer in
            layer.elements.compactMap { element in
                if case .image(let box) = element { return box.latex }
                return nil
            }
        }
        XCTAssertEqual(sources, ["p = mv\n\\quad (1)", "E = hf\r\\quad (2)", "V = IR\r\n\\quad (3)"])
    }

    func testHiddenLayerIsNotDrawn() throws {
        let stroke = Stroke(
            tool: "pen",
            color: Rgba(r: 255, g: 0, b: 0),
            width: 4,
            points: [StrokePoint(x: 10, y: 10, z: -1), StrokePoint(x: 40, y: 10, z: -1)]
        )
        let hidden = Layer(name: nil, elements: [.stroke(stroke)], node: XmlElement(name: "layer"), visible: false)
        let shown = Stroke(
            tool: "pen",
            color: Rgba(r: 0, g: 0, b: 255),
            width: 4,
            points: [StrokePoint(x: 10, y: 30, z: -1), StrokePoint(x: 40, y: 30, z: -1)]
        )
        let visible = Layer(name: nil, elements: [.stroke(shown)], node: XmlElement(name: "layer"), visible: true)
        let page = Page(
            width: 60,
            height: 50,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [hidden, visible],
            node: XmlElement(name: "page")
        )
        let bitmap = try render(page, cache: ImageCache(), assets: PdfAssetBag())
        let red = bitmap.pixel(x: 20, y: 10)
        let blue = bitmap.pixel(x: 20, y: 30)
        XCTAssertGreaterThan(Int(red.r), 240)
        XCTAssertGreaterThan(Int(red.g), 240)
        XCTAssertGreaterThan(Int(red.b), 240)
        XCTAssertGreaterThan(Int(blue.b), 200)
        XCTAssertLessThan(Int(blue.r), 40)
    }

    func testPngAndJpegSizesAndPdfSniff() {
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png.append(Data(count: 8))
        png.append(contentsOf: [0, 0, 0, 16, 0, 0, 0, 8])
        XCTAssertEqual(ImageDecoder.pngSize(png)?.w, 16)
        XCTAssertEqual(ImageDecoder.pngSize(png)?.h, 8)
        XCTAssertTrue(ImageDecoder.isPDF(Data("%PDF-1.7".utf8)))
        XCTAssertFalse(ImageDecoder.isPDF(png))
    }

    private func render(
        _ page: Page,
        cache: ImageCache,
        assets: PdfAssetBag,
        pdf: PdfPaint? = nil
    ) throws -> BitmapContext {
        let width = max(1, Int(page.width.rounded()))
        let height = max(1, Int(page.height.rounded()))
        let bitmap = try XCTUnwrap(BitmapContext(width: width, height: height))
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
            scale: 1,
            into: bitmap,
            cache: cache,
            assets: assets,
            pdf: pdf
        )
        return bitmap
    }

    /// A fixture page with the files beside its notebook, the way `FixtureGenerator` draws it.
    private func render(_ page: Page, in folder: URL) throws -> BitmapContext {
        var assets = PdfAssetBag(xoppName: "doc.xopp")
        for name in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            guard name != "doc.xopp", !name.hasPrefix("ref") else { continue }
            let url = folder.appendingPathComponent(name)
            if url.hasDirectoryPath { continue }
            if let data = try? Data(contentsOf: url) { assets.files[name] = data }
        }
        var pdf: PdfPaint?
        if case .pdf(let index, let filename, let domain) = page.background,
           let url = PdfLookup.fileURL(
               beside: folder.appendingPathComponent("doc.xopp"),
               filename: filename,
               domain: domain
           ) {
            let handle = try PdfDocumentHandle(url: url)
            let backdrop = try XCTUnwrap(PdfBackdropRenderer.renderPage(handle, pageIndex: index, zoom: 1))
            pdf = PdfPaint(image: backdrop.image, placement: .page)
        }
        return try render(page, cache: ImageCache(), assets: assets, pdf: pdf)
    }

    private func forEachReferencePage(
        _ body: (_ label: String, _ page: Page, _ ours: BitmapContext, _ reference: BitmapContext, _ folder: URL) throws -> Void
    ) throws {
        for fixture in fixtures {
            let folder = fixturesRoot().appendingPathComponent(fixture.id)
            let document = try loadDocument(fixture.id)
            XCTAssertEqual(document.pages.count, fixture.pages, fixture.id)
            let names = fixture.pages == 1 ? ["p.png"] : (1...fixture.pages).map { "p-\($0).png" }
            let found = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("ref").path)
            XCTAssertEqual(found.filter { !$0.hasPrefix(".") }.sorted(), names.sorted(), "\(fixture.id) references")
            for (page, name) in zip(document.pages, names) {
                let label = "\(fixture.id)-\(name)"
                let ours = try render(page, in: folder)
                let reference = try loadPNG(folder.appendingPathComponent("ref/\(name)"))
                guard ours.width == reference.width, ours.height == reference.height else {
                    XCTFail("\(label) size \(ours.width)x\(ours.height), reference \(reference.width)x\(reference.height)")
                    continue
                }
                try body(label, page, ours, reference, folder)
            }
        }
    }

    /// The share of pixels with a channel more than `softLevels` off, and the largest channel difference.
    private func compare(_ left: BitmapContext, _ right: BitmapContext) -> (share: Double, worst: Int) {
        var over = 0
        var worst = 0
        for y in 0..<left.height {
            for x in 0..<left.width {
                let a = left.pixel(x: x, y: y)
                let b = right.pixel(x: x, y: y)
                let difference = max(
                    abs(Int(a.r) - Int(b.r)),
                    abs(Int(a.g) - Int(b.g)),
                    abs(Int(a.b) - Int(b.b)),
                    abs(Int(a.a) - Int(b.a))
                )
                if difference > softLevels { over += 1 }
                worst = max(worst, difference)
            }
        }
        return (Double(over) / Double(left.width * left.height), worst)
    }

    private func loadDocument(_ id: String) throws -> XoppDocument {
        let url = fixturesRoot().appendingPathComponent("\(id)/doc.xopp")
        return try readXopp(Data(contentsOf: url))
    }

    private func fixturesRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/kallio")
    }

    private func loadPNG(_ url: URL) throws -> BitmapContext {
        let data = try Data(contentsOf: url)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw XoppFormatError("could not read \(url.lastPathComponent)")
        }
        let bitmap = try XCTUnwrap(BitmapContext(width: image.width, height: image.height))
        bitmap.context.saveGState()
        bitmap.context.concatenate(bitmap.context.ctm.inverted())
        bitmap.context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        bitmap.context.restoreGState()
        return bitmap
    }

    /// What we drew, kept in `.diff/` (gitignored) to compare by eye with the reference.
    private func writeDiff(_ ours: BitmapContext, name: String) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(".diff")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("fixture-\(name)")
        guard let image = ours.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}
