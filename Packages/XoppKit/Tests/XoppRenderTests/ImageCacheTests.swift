import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
import XoppCore
@testable import XoppRender

final class ImageCacheTests: XCTestCase {
    func testSameBoxDecodesOnceAndADifferentBoxDoesNot() {
        let cache = ImageCache()
        let first = imageBox(png(width: 12, height: 8, red: 255, green: 0, blue: 0))
        let second = imageBox(png(width: 12, height: 8, red: 0, green: 0, blue: 255))
        XCTAssertNotNil(cache.decoded(for: first))
        XCTAssertNotNil(cache.decoded(for: first))
        XCTAssertEqual(cache.decodes, 1)
        XCTAssertNotNil(cache.decoded(for: second))
        XCTAssertEqual(cache.decodes, 2)
        XCTAssertTrue(cache.contains(first))
    }

    func testLeastRecentlyUsedImageIsTheOneDropped() {
        let probe = ImageCache()
        let sample = imageBox(png(width: 16, height: 16, red: 10, green: 10, blue: 10))
        XCTAssertNotNil(probe.decoded(for: sample))
        let one = probe.usedBytes
        XCTAssertGreaterThan(one, 0)
        let cache = ImageCache(byteBudget: one * 2)
        let first = imageBox(png(width: 16, height: 16, red: 255, green: 0, blue: 0))
        let second = imageBox(png(width: 16, height: 16, red: 0, green: 255, blue: 0))
        let third = imageBox(png(width: 16, height: 16, red: 0, green: 0, blue: 255))
        XCTAssertNotNil(cache.decoded(for: first))
        XCTAssertNotNil(cache.decoded(for: second))
        XCTAssertNotNil(cache.decoded(for: first))
        XCTAssertNotNil(cache.decoded(for: third))
        XCTAssertEqual(cache.decodes, 3)
        XCTAssertTrue(cache.contains(first))
        XCTAssertFalse(cache.contains(second))
        XCTAssertNotNil(cache.decoded(for: first))
        XCTAssertEqual(cache.decodes, 3)
        XCTAssertNotNil(cache.decoded(for: second))
        XCTAssertEqual(cache.decodes, 4)
    }

    func testRemoveAllDropsThePicture() {
        let cache = ImageCache()
        let box = imageBox(png(width: 8, height: 8, red: 1, green: 2, blue: 3))
        XCTAssertNotNil(cache.decoded(for: box))
        cache.removeAll()
        XCTAssertFalse(cache.contains(box))
        XCTAssertEqual(cache.usedBytes, 0)
        XCTAssertNotNil(cache.decoded(for: box))
        XCTAssertEqual(cache.decodes, 2)
    }

    func testThumbnailKeepsTheFullNaturalSize() throws {
        let data = png(width: 80, height: 40, red: 200, green: 20, blue: 20)
        let decoded = try XCTUnwrap(ImageDecoder.decode(data, maxPixelSize: 16))
        guard case .bitmap(let image, let naturalW, let naturalH) = decoded else {
            return XCTFail("png became \(decoded)")
        }
        XCTAssertLessThanOrEqual(max(image.width, image.height), 16)
        XCTAssertEqual(naturalW, 80, accuracy: 0.1)
        XCTAssertEqual(naturalH, 40, accuracy: 0.1)
    }

    func testExifOrientationSwapsTheNaturalSize() throws {
        let upright = try XCTUnwrap(BitmapContext(width: 40, height: 20)?.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, upright, [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let decoded = try XCTUnwrap(ImageDecoder.decode(data as Data, maxPixelSize: 64))
        guard case .bitmap(let image, let naturalW, let naturalH) = decoded else {
            return XCTFail("jpeg became \(decoded)")
        }
        XCTAssertEqual(naturalW, 20, accuracy: 0.1)
        XCTAssertEqual(naturalH, 40, accuracy: 0.1)
        XCTAssertGreaterThan(image.height, image.width)
    }

    func testPdfFormulaKeepsTheExactCropBoxAndDrawsVectors() throws {
        let payload = pdf(width: 20.5, height: 12.25)
        let decoded = try XCTUnwrap(ImageDecoder.decode(payload))
        guard case .pdf(_, _, let naturalW, let naturalH) = decoded else {
            return XCTFail("pdf became a bitmap")
        }
        XCTAssertEqual(naturalW, 20.5, accuracy: 1e-6)
        XCTAssertEqual(naturalH, 12.25, accuracy: 1e-6)
        XCTAssertNotEqual(naturalW, naturalW.rounded(.up))

        let box = ImageBox(
            kind: .teximage,
            matrix: nil,
            legacy: LegacyFrame(left: 10, top: 10, right: 30.5, bottom: 22.25),
            payload: PayloadRef(XmlText(payload.base64EncodedString()))
        )
        let page = Page(
            width: 80,
            height: 60,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [Layer(name: nil, elements: [.image(box)], node: XmlElement(name: "layer"))],
            node: XmlElement(name: "page")
        )
        let bitmap = try XCTUnwrap(BitmapContext(width: 160, height: 120))
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: 80, height: 60),
            scale: 2,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        let top = bitmap.pixel(x: 22, y: 22)
        let below = bitmap.pixel(x: 22, y: 50)
        XCTAssertGreaterThan(Int(top.r), 200, "vector mark \(top)")
        XCTAssertLessThan(Int(top.b), 40)
        XCTAssertGreaterThan(Int(below.r), 240, "below the mark \(below)")
    }

    func testPixmapUsesTheExactNameAndCachesTheDecode() throws {
        let orange = png(width: 8, height: 8, red: 240, green: 80, blue: 20)
        let page = Page(
            width: 32,
            height: 24,
            background: .pixmap(filename: "bg_1.png", domain: "attach"),
            layers: [],
            node: XmlElement(name: "page")
        )
        let missed = try render(page, assets: PdfAssetBag(files: ["xbg_1.png": orange], xoppName: "notes.xopp"))
        XCTAssertGreaterThan(Int(missed.pixel(x: 2, y: 2).r), 240)
        let cache = ImageCache()
        let bag = PdfAssetBag(files: ["notes.xopp.bg_1.png": orange], xoppName: "notes.xopp")
        let hit = try render(page, cache: cache, assets: bag)
        XCTAssertGreaterThan(Int(hit.pixel(x: 2, y: 2).r), 200)
        XCTAssertLessThan(Int(hit.pixel(x: 2, y: 2).b), 80)
        _ = try render(page, cache: cache, assets: bag)
        XCTAssertEqual(cache.decodes, 1)
    }

    private func render(
        _ page: Page,
        cache: ImageCache = ImageCache(),
        assets: PdfAssetBag
    ) throws -> BitmapContext {
        let bitmap = try XCTUnwrap(BitmapContext(width: Int(page.width), height: Int(page.height)))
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

    private func imageBox(_ data: Data) -> ImageBox {
        ImageBox(
            kind: .image,
            matrix: Matrix.translation(x: 0, y: 0),
            legacy: nil,
            payload: PayloadRef(XmlText(data.base64EncodedString()))
        )
    }

    private func png(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) -> Data {
        let bitmap = BitmapContext(width: width, height: height)!
        bitmap.context.setFillColor(
            red: CGFloat(red) / 255,
            green: CGFloat(green) / 255,
            blue: CGFloat(blue) / 255,
            alpha: 1
        )
        bitmap.context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, bitmap.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private func pdf(width: CGFloat, height: CGFloat) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let consumer = CGDataConsumer(data: data as CFMutableData)!
        let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: height - 4, width: 6, height: 4))
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
