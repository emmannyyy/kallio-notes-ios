import CoreGraphics
import Foundation
import ImageIO
import XCTest
import XoppCore
@testable import XoppRender

/// Whole-page renders against the Xournal++ reference PNGs that ship with the public fixtures.
/// A fixture with no `ref/` is skipped: the installed Xournal++ 1.2 cannot open fileversion-5 text.
final class FixtureRenderTests: XCTestCase {
    func testFixturesMatchTheReference() throws {
        // Limits are the first measured mismatch (threshold 8) plus half a percent.
        let cases: [(id: String, pages: [String], limit: Double)] = [
            ("strokes", ["p.png"], 0.0135),
            ("layers", ["p.png"], 0.0054),
            ("text-fileversion-4", ["p.png"], 0.0082),
            ("image-fileversion-4", ["p.png"], 0.0106),
            ("latex-fileversion-4", ["p.png"], 0.0226),
            ("linebreaksLatex", ["p.png"], 0.0134),
            ("pages", (1...10).map { "p-\($0).png" }, 0.0181),
        ]
        for item in cases {
            let document = try loadDocument(item.id)
            var assets: [String: Data] = [:]
            if item.id == "pages" {
                let sidecar = fixturesRoot().appendingPathComponent("pages/pages.xopp.bg_1.png")
                assets["bg_1.png"] = try Data(contentsOf: sidecar)
            }
            let cache = ImageCache()
            for (index, name) in item.pages.enumerated() {
                let referenceURL = fixturesRoot().appendingPathComponent("\(item.id)/ref/\(name)")
                guard FileManager.default.fileExists(atPath: referenceURL.path) else {
                    print("m2d skip \(item.id) \(name): no reference")
                    continue
                }
                let page = document.pages[index]
                let ours = try render(page, cache: cache, assets: assets)
                let reference = try loadPNG(referenceURL)
                XCTAssertEqual(ours.width, reference.width, "\(item.id) \(name) width")
                XCTAssertEqual(ours.height, reference.height, "\(item.id) \(name) height")
                let whole = CGRect(x: 0, y: 0, width: ours.width, height: ours.height)
                let fraction = mismatch(ours, reference, channelThreshold: 8)
                print(String(format: "m2d %@ %@ threshold 8: %.4f%%", item.id, name, fraction * 100))
                if fraction >= item.limit {
                    try writeDiff(ours, reference, name: "\(item.id)-\(name)")
                }
                XCTAssertLessThan(
                    fraction,
                    item.limit,
                    String(format: "%@ %@ %.4f%% >= %.2f%%", item.id, name, fraction * 100, item.limit * 100)
                )
            }
            if item.id == "image-fileversion-4" || item.id == "latex-fileversion-4" {
                let again = ImageCache()
                _ = try render(document.pages[0], cache: again, assets: assets)
                _ = try render(document.pages[0], cache: again, assets: assets)
                XCTAssertEqual(again.decodes, 1, item.id)
            }
        }
    }

    func testTextInkOriginIsWithinOnePixel() throws {
        // links-fileversion-5's reference PNG is solid white, so it has no ink box to match.
        for id in ["text-fileversion-4", "layers"] {
            let document = try loadDocument(id)
            let page = document.pages[0]
            let full = try render(page, cache: ImageCache(), assets: [:])
            let paperPage = Page(
                width: page.width,
                height: page.height,
                background: page.background,
                layers: [],
                node: page.node
            )
            let paper = try render(paperPage, cache: ImageCache(), assets: [:])
            let reference = try loadPNG(fixturesRoot().appendingPathComponent("\(id)/ref/p.png"))
            let ours = try XCTUnwrap(inkBox(full, against: paper, threshold: 24), id)
            let ref = try XCTUnwrap(inkBox(reference, against: paper, threshold: 24), id)
            print("m2d \(id) ink ours \(ours) reference \(ref)")
            XCTAssertLessThanOrEqual(abs(ours.minX - ref.minX), 1, "\(id) x ours \(ours) reference \(ref)")
            XCTAssertLessThanOrEqual(abs(ours.minY - ref.minY), 1, "\(id) y ours \(ours) reference \(ref)")
        }
    }

    /// The reference PNG for this page is transparent except the word "p11".
    /// The pixmap itself is still drawn; a corner of the sidecar is not white.
    func testPixmapPageDrawsTheSidecar() throws {
        let document = try loadDocument("pages")
        let sidecar = try Data(contentsOf: fixturesRoot().appendingPathComponent("pages/pages.xopp.bg_1.png"))
        let bitmap = try render(document.pages[10], cache: ImageCache(), assets: ["bg_1.png": sidecar])
        let corner = bitmap.pixel(x: 2, y: 2)
        XCTAssertLessThan(Int(corner.g), 200)
        XCTAssertGreaterThan(Int(corner.r), 180)
    }

    func testLatexTextKeepsLiteralNewlines() throws {
        let document = try loadDocument("linebreaksLatex")
        let sources: [String] = document.pages[0].layers.flatMap { layer in
            layer.elements.compactMap { element in
                if case .image(let box) = element { return box.latex }
                return nil
            }
        }
        XCTAssertEqual(sources, ["{.\n}", "{.\r}", "{.\r\n}"])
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
        let bitmap = try render(page, cache: ImageCache(), assets: [:])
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

    private func render(_ page: Page, cache: ImageCache, assets: [String: Data]) throws -> BitmapContext {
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
            .appendingPathComponent("Fixtures/public")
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

    /// Pixels the reference leaves transparent (the pixmap page's export) are not compared.
    private func mismatch(_ ours: BitmapContext, _ reference: BitmapContext, channelThreshold: Int) -> Double {
        let width = min(ours.width, reference.width)
        let height = min(ours.height, reference.height)
        var differ = 0
        var total = 0
        for y in 0..<height {
            for x in 0..<width {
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

    private func inkBox(_ bitmap: BitmapContext, against paper: BitmapContext, threshold: Int) -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var minX = bitmap.width
        var minY = bitmap.height
        var maxX = -1
        var maxY = -1
        let width = min(bitmap.width, paper.width)
        let height = min(bitmap.height, paper.height)
        for y in 0..<height {
            for x in 0..<width {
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
