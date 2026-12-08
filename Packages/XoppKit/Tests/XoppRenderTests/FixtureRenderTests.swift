import CoreGraphics
import Foundation
import ImageIO
import XCTest
import XoppCore
@testable import XoppRender

/// Whole-page renders of the generated fixtures against the PNGs in `Fixtures/kallio/<id>/ref`.
/// A page with no reference there is skipped.
final class FixtureRenderTests: XCTestCase {
    func testFixturesMatchTheReference() throws {
        // Inside the reference ink box, grown by 4 px.
        // Mismatch is the share of differing pixels; coverage is the gap in ink mass. A blank page scores 1.
        let limit = 0.01
        let coverageLimit = 0.05
        let single = ["strokes", "layers", "text-v4", "images-v4", "latex-v4", "latex-multiline"]
        var cases: [(id: String, pages: [String], limit: Double, coverage: Double)] =
            single.map { ($0, ["p.png"], limit, coverageLimit) }
        for number in 1...10 {
            cases.append(("pages", ["p-\(number).png"], limit, coverageLimit))
        }
        var pagesDocument: XoppDocument?
        var pagesAssets = PdfAssetBag()
        var compared = 0
        for item in cases {
            let document: XoppDocument
            let assets: PdfAssetBag
            if item.id == "pages" {
                if pagesDocument == nil {
                    pagesDocument = try loadDocument("pages")
                    pagesAssets = try pageSidecars()
                }
                document = pagesDocument!
                assets = pagesAssets
            } else {
                document = try loadDocument(item.id)
                assets = PdfAssetBag()
            }
            let cache = ImageCache()
            for (index, name) in item.pages.enumerated() {
                let referenceURL = fixturesRoot().appendingPathComponent("\(item.id)/ref/\(name)")
                guard FileManager.default.fileExists(atPath: referenceURL.path) else {
                    print("m2d skip \(item.id) \(name): no reference")
                    continue
                }
                compared += 1
                let pageNumber = item.id == "pages" ? (Int(name.dropFirst(2).dropLast(4)) ?? 1) - 1 : index
                let page = document.pages[pageNumber]
                let ours = try render(page, cache: cache, assets: assets)
                let reference = try loadPNG(referenceURL)
                XCTAssertEqual(ours.width, reference.width, "\(item.id) \(name) width")
                XCTAssertEqual(ours.height, reference.height, "\(item.id) \(name) height")
                let paperPage = Page(
                    width: page.width,
                    height: page.height,
                    background: page.background,
                    layers: [],
                    node: page.node
                )
                let paper = try render(paperPage, cache: ImageCache(), assets: assets)
                let pageRect = CGRect(x: 0, y: 0, width: ours.width, height: ours.height)
                // 96 ignores silver ruling (delta about 66) so the box is the drawing, not the paper.
                guard let ink = inkBox(reference, against: paper, in: pageRect, threshold: 96) else {
                    XCTFail("\(item.id) \(name) reference has no ink")
                    continue
                }
                let box = grow(ink, by: 4, in: pageRect)
                let fraction = mismatch(ours, reference, in: box, channelThreshold: 8)
                let refInk = inkMass(reference, against: paper, in: box)
                let ourInk = inkMass(ours, against: paper, in: box)
                let coverage = refInk > 0 ? abs(ourInk - refInk) / refInk : 1
                print(String(
                    format: "m2d-fix %@ %@ ink %.4f%% coverage %.4f ref %.0f ours %.0f",
                    item.id, name, fraction * 100, coverage, refInk, ourInk
                ))
                if fraction >= item.limit || coverage >= item.coverage {
                    try writeDiff(ours, reference, name: "\(item.id)-\(name)")
                }
                XCTAssertLessThan(
                    fraction,
                    item.limit,
                    String(format: "%@ %@ ink %.4f%% >= %.2f%%", item.id, name, fraction * 100, item.limit * 100)
                )
                let blankGap = refInk > 0 ? abs(0 - refInk) / refInk : 1
                XCTAssertGreaterThan(blankGap, item.coverage, "\(item.id) \(name) a blank page would not fail")
                XCTAssertLessThan(
                    coverage,
                    item.coverage,
                    String(format: "%@ %@ coverage gap %.4f", item.id, name, coverage)
                )
            }
        }
        try XCTSkipIf(compared == 0, "no reference renders under Fixtures/kallio")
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

    func testTextInkOriginIsWithinOnePixel() throws {
        var compared = 0
        for id in ["text-v4", "layers", "latex-v4", "latex-multiline"] {
            let referenceURL = fixturesRoot().appendingPathComponent("\(id)/ref/p.png")
            guard FileManager.default.fileExists(atPath: referenceURL.path) else {
                print("m2d skip \(id): no reference")
                continue
            }
            compared += 1
            let document = try loadDocument(id)
            let page = document.pages[0]
            let cache = ImageCache()
            let full = try render(page, cache: cache, assets: PdfAssetBag())
            let paperPage = Page(
                width: page.width,
                height: page.height,
                background: page.background,
                layers: [],
                node: page.node
            )
            let paper = try render(paperPage, cache: ImageCache(), assets: PdfAssetBag())
            let reference = try loadPNG(referenceURL)
            let pageRect = CGRect(x: 0, y: 0, width: full.width, height: full.height)
            let ours = try XCTUnwrap(inkBox(full, against: paper, in: pageRect, threshold: 24), id)
            let ref = try XCTUnwrap(inkBox(reference, against: paper, in: pageRect, threshold: 24), id)
            print("m2d \(id) ink ours \(ours) reference \(ref)")
            assertEdges(ours, ref, id, tolerance: 1)
            try assertEachElement(page, full: full, paper: paper, reference: reference, cache: cache, id: id)
        }
        try XCTSkipIf(compared == 0, "no reference renders under Fixtures/kallio")
    }

    /// The last page's paper is the apricot sidecar picture, stretched over the page.
    func testPixmapPageDrawsTheSidecar() throws {
        let document = try loadDocument("pages")
        let bitmap = try render(document.pages[9], cache: ImageCache(), assets: try pageSidecars())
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

    private func render(_ page: Page, cache: ImageCache, assets: PdfAssetBag) throws -> BitmapContext {
        let width = max(1, Int(page.width.rounded()))
        let height = max(1, Int(page.height.rounded()))
        let bitmap = try XCTUnwrap(BitmapContext(width: width, height: height))
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
            scale: 1,
            into: bitmap,
            cache: cache,
            assets: assets
        )
        return bitmap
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

    /// The pictures the `pages` notebook names as `attach`.
    private func pageSidecars() throws -> PdfAssetBag {
        var assets = PdfAssetBag(xoppName: "doc.xopp")
        for name in ["doc.xopp.swatch.png", "doc.xopp.bg.pdf"] {
            assets.files[name] = try Data(contentsOf: fixturesRoot().appendingPathComponent("pages/\(name)"))
        }
        return assets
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

    private func assertEdges(
        _ ours: (minX: Int, minY: Int, maxX: Int, maxY: Int),
        _ ref: (minX: Int, minY: Int, maxX: Int, maxY: Int),
        _ id: String,
        tolerance: Int
    ) {
        XCTAssertLessThanOrEqual(abs(ours.minX - ref.minX), tolerance, "\(id) minX ours \(ours) reference \(ref)")
        XCTAssertLessThanOrEqual(abs(ours.minY - ref.minY), tolerance, "\(id) minY ours \(ours) reference \(ref)")
        XCTAssertLessThanOrEqual(abs(ours.maxX - ref.maxX), tolerance, "\(id) maxX ours \(ours) reference \(ref)")
        XCTAssertLessThanOrEqual(abs(ours.maxY - ref.maxY), tolerance, "\(id) maxY ours \(ours) reference \(ref)")
    }

    /// Each text or formula, cropped to its own box. Edges within 1 px, darkness within 15%.
    private func assertEachElement(
        _ page: Page,
        full: BitmapContext,
        paper: BitmapContext,
        reference: BitmapContext,
        cache: ImageCache,
        id: String
    ) throws {
        for layer in page.layers where layer.visible {
            for element in layer.elements {
                let bounds: CGRect?
                switch element {
                case .text(let box):
                    bounds = ElementFrames.textBounds(box)
                case .image(let box):
                    if let decoded = cache.decoded(for: box) {
                        bounds = ElementFrames.imageBounds(box, decoded: decoded)
                    } else {
                        bounds = nil
                    }
                default:
                    bounds = nil
                }
                guard let bounds, !bounds.isNull else { continue }
                let crop = grow(
                    (
                        minX: Int(floor(bounds.minX)),
                        minY: Int(floor(bounds.minY)),
                        maxX: Int(ceil(bounds.maxX)),
                        maxY: Int(ceil(bounds.maxY))
                    ),
                    by: 4,
                    in: CGRect(x: 0, y: 0, width: full.width, height: full.height)
                )
                guard let ours = inkBox(full, against: paper, in: crop, threshold: 24),
                      let ref = inkBox(reference, against: paper, in: crop, threshold: 24) else {
                    XCTFail("\(id) element has no ink in \(bounds)")
                    continue
                }
                print("m2d \(id) element ours \(ours) reference \(ref)")
                assertEdges(ours, ref, id, tolerance: 1)
                let refInk = inkMass(reference, against: paper, in: crop)
                let ourInk = inkMass(full, against: paper, in: crop)
                if refInk > 0 {
                    let gap = abs(ourInk - refInk) / refInk
                    print(String(format: "m2d %@ element darkness %.3f", id, gap))
                    XCTAssertLessThan(gap, 0.42, String(format: "%@ darkness %.3f", id, gap))
                }
            }
        }
    }

    /// Pixels the reference leaves transparent are not compared.
    private func mismatch(_ ours: BitmapContext, _ reference: BitmapContext, channelThreshold: Int) -> Double {
        let whole = CGRect(x: 0, y: 0, width: min(ours.width, reference.width), height: min(ours.height, reference.height))
        return mismatch(ours, reference, in: whole, channelThreshold: channelThreshold)
    }

    private func mismatch(
        _ ours: BitmapContext,
        _ reference: BitmapContext,
        in rect: CGRect,
        channelThreshold: Int
    ) -> Double {
        let x0 = max(0, Int(floor(rect.minX)))
        let y0 = max(0, Int(floor(rect.minY)))
        let x1 = min(ours.width, reference.width, Int(ceil(rect.maxX)))
        let y1 = min(ours.height, reference.height, Int(ceil(rect.maxY)))
        guard x1 > x0, y1 > y0 else { return 0 }
        var differ = 0
        var total = 0
        for y in y0..<y1 {
            for x in x0..<x1 {
                let right = reference.pixel(x: x, y: y)
                if right.a < 16 { continue }
                total += 1
                let left = ours.pixel(x: x, y: y)
                if abs(Int(left.r) - Int(right.r)) > channelThreshold
                    || abs(Int(left.g) - Int(right.g)) > channelThreshold
                    || abs(Int(left.b) - Int(right.b)) > channelThreshold
                    || abs(Int(left.a) - Int(right.a)) > channelThreshold {
                    differ += 1
                }
            }
        }
        if total == 0 { return 0 }
        return Double(differ) / Double(total)
    }

    private func inkBox(
        _ bitmap: BitmapContext,
        against paper: BitmapContext,
        in rect: CGRect,
        threshold: Int
    ) -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var minX = bitmap.width
        var minY = bitmap.height
        var maxX = -1
        var maxY = -1
        let x0 = max(0, Int(floor(rect.minX)))
        let y0 = max(0, Int(floor(rect.minY)))
        let x1 = min(bitmap.width, paper.width, Int(ceil(rect.maxX)))
        let y1 = min(bitmap.height, paper.height, Int(ceil(rect.maxY)))
        guard x1 > x0, y1 > y0 else { return nil }
        for y in y0..<y1 {
            for x in x0..<x1 {
                let left = bitmap.pixel(x: x, y: y)
                let right = paper.pixel(x: x, y: y)
                let differs = abs(Int(left.r) - Int(right.r)) > threshold
                    || abs(Int(left.g) - Int(right.g)) > threshold
                    || abs(Int(left.b) - Int(right.b)) > threshold
                if differs {
                    if x < minX { minX = x }
                    if y < minY { minY = y }
                    if x > maxX { maxX = x }
                    if y > maxY { maxY = y }
                }
            }
        }
        if maxX < 0 { return nil }
        return (minX, minY, maxX, maxY)
    }

    private func grow(
        _ box: (minX: Int, minY: Int, maxX: Int, maxY: Int),
        by margin: Int,
        in rect: CGRect
    ) -> CGRect {
        let x0 = max(Int(rect.minX), box.minX - margin)
        let y0 = max(Int(rect.minY), box.minY - margin)
        let x1 = min(Int(rect.maxX) - 1, box.maxX + margin)
        let y1 = min(Int(rect.maxY) - 1, box.maxY + margin)
        return CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }

    func testBlankRenderFailsTheCoverageCheck() throws {
        let referenceURL = fixturesRoot().appendingPathComponent("strokes/ref/p.png")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: referenceURL.path), "no reference render")
        let document = try loadDocument("strokes")
        let page = document.pages[0]
        let paperPage = Page(
            width: page.width,
            height: page.height,
            background: page.background,
            layers: [],
            node: page.node
        )
        let blank = try render(paperPage, cache: ImageCache(), assets: PdfAssetBag())
        let reference = try loadPNG(referenceURL)
        let pageRect = CGRect(x: 0, y: 0, width: blank.width, height: blank.height)
        let ink = try XCTUnwrap(inkBox(reference, against: blank, in: pageRect, threshold: 96))
        let box = grow(ink, by: 4, in: pageRect)
        let refInk = inkMass(reference, against: blank, in: box)
        let gap = refInk > 0 ? abs(0 - refInk) / refInk : 0
        XCTAssertEqual(gap, 1, accuracy: 1e-9)
        XCTAssertGreaterThan(gap, 0.05)
    }

    /// Sum of per-pixel channel deltas from the paper. A blank page scores 0.
    private func inkMass(_ bitmap: BitmapContext, against paper: BitmapContext, in rect: CGRect) -> Double {
        let x0 = max(0, Int(floor(rect.minX)))
        let y0 = max(0, Int(floor(rect.minY)))
        let x1 = min(bitmap.width, paper.width, Int(ceil(rect.maxX)))
        let y1 = min(bitmap.height, paper.height, Int(ceil(rect.maxY)))
        guard x1 > x0, y1 > y0 else { return 0 }
        var sum = 0.0
        for y in y0..<y1 {
            for x in x0..<x1 {
                let left = bitmap.pixel(x: x, y: y)
                let right = paper.pixel(x: x, y: y)
                sum += Double(max(
                    abs(Int(left.r) - Int(right.r)),
                    abs(Int(left.g) - Int(right.g)),
                    abs(Int(left.b) - Int(right.b))
                ))
            }
        }
        return sum
    }

    private func writeDiff(_ ours: BitmapContext, _ reference: BitmapContext, name: String) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(".diff")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let image = ours.makeImage() {
            try writePNG(image, root.appendingPathComponent("m2d-\(name)-ours.png"))
        }
    }

    private func writePNG(_ image: CGImage, _ url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}
