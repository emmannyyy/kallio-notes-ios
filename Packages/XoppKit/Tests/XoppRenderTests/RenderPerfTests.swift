import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
import XoppCore
@testable import XoppRender

/// Release budgets for a dense page. Debug limits are looser; the gate is `-c release`.
final class RenderPerfTests: XCTestCase {
    func testTileOfFiveThousandStrokesStaysUnderTwentyMilliseconds() {
        var elements: [Element] = []
        elements.reserveCapacity(5_000)
        for i in 0..<5_000 {
            let inside = i < 24
            let x = inside ? 16 + Double(i % 6) * 28 : 3_200 + Double(i % 70) * 18
            let y = inside ? 16 + Double(i / 6) * 22 : 3_200 + Double(i / 70) * 14
            var points: [StrokePoint] = []
            points.reserveCapacity(8)
            for k in 0..<8 {
                points.append(StrokePoint(x: x + Double(k) * 1.5, y: y, z: -1))
            }
            elements.append(.stroke(Stroke(tool: "pen", color: black, width: 1.4, points: points)))
        }
        let snapshot = PageSnapshot(
            width: 2_000,
            height: 2_000,
            background: .solid(color: white, style: "plain", config: ""),
            revision: 1,
            layers: [elements]
        )
        let region = CGRect(x: 0, y: 0, width: 512, height: 512)
        guard let bitmap = BitmapContext(width: 512, height: 512) else {
            return XCTFail("bitmap")
        }
        let cache = ImageCache()
        render(snapshot, region: region, scale: 1, into: bitmap, cache: cache)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            render(snapshot, region: region, scale: 1, into: bitmap, cache: cache)
        }
        let ms = milliseconds(elapsed)
        print(String(format: "m6a tile 5000 strokes %.3f ms", ms))
        #if DEBUG
        let limit = Duration.seconds(2)
        #else
        let limit = Duration.milliseconds(20)
        #endif
        XCTAssertLessThan(elapsed, limit, String(format: "tile %.3f ms", ms))
    }

    func testQueueOrderIsVisibleThenMarginThenPreviewThenSidebar() {
        XCTAssertGreaterThan(RasterPriority.visibleTile, RasterPriority.marginTile)
        XCTAssertGreaterThan(RasterPriority.marginTile, RasterPriority.preview)
        XCTAssertGreaterThan(RasterPriority.preview, RasterPriority.nearbyPreview)
        XCTAssertGreaterThan(RasterPriority.nearbyPreview, RasterPriority.sidebarThumbnail)
    }

    func testFormulaAndPhotoPageCullsAndDownsamples() {
        let photo = solidPNG(width: 480, height: 360)
        let formula = tinyPDF()
        var elements: [Element] = []
        elements.reserveCapacity(80)
        var hitPhoto: ImageBox?
        for i in 0..<20 {
            let hits = i == 0
            let left = hits ? 8.0 : 400 + Double(i) * 30
            let top = hits ? 8.0 : 500.0
            let box = imageBox(photo, kind: .image, left: left, top: top, width: 36, height: 28)
            if hits { hitPhoto = box }
            elements.append(.image(box))
        }
        for i in 0..<60 {
            let hits = i == 0
            let left = hits ? 8.0 : 160 + Double(i % 10) * 42
            let top = hits ? 48.0 : 180 + Double(i / 10) * 36
            elements.append(.image(imageBox(formula, kind: .teximage, left: left, top: top, width: 40, height: 18)))
        }
        let snapshot = PageSnapshot(
            width: 1_200,
            height: 900,
            background: .solid(color: white, style: "plain", config: ""),
            revision: 1,
            layers: [elements]
        )
        let region = CGRect(x: 0, y: 0, width: 120, height: 90)
        guard let bitmap = BitmapContext(width: 120, height: 90) else {
            return XCTFail("bitmap")
        }
        let cache = ImageCache()
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            render(snapshot, region: region, scale: 1, into: bitmap, cache: cache)
        }
        let ms = milliseconds(elapsed)
        print(String(format: "m6a formula+photo tile %.3f ms decodes %d bytes %d", ms, cache.decodes, cache.usedBytes))
        XCTAssertEqual(cache.decodes, 2)
        XCTAssertLessThan(cache.usedBytes, 200_000)
        let photoBox = hitPhoto!
        guard case .bitmap(let image, _, _) = cache.decoded(for: photoBox, maxPixelSize: 36) else {
            return XCTFail("photo was not a bitmap")
        }
        XCTAssertLessThanOrEqual(max(image.width, image.height), 48)
        #if DEBUG
        let limit = Duration.seconds(2)
        #else
        let limit = Duration.milliseconds(50)
        #endif
        XCTAssertLessThan(elapsed, limit, String(format: "page tile %.3f ms", ms))

        let keep = Set([ObjectIdentifier(photoBox)])
        cache.drop(keepingBoxes: keep, keepingFiles: [])
        XCTAssertTrue(cache.contains(photoBox))
        XCTAssertEqual(cache.decodes, 2)
    }

    private func render(
        _ snapshot: PageSnapshot,
        region: CGRect,
        scale: Double,
        into bitmap: BitmapContext,
        cache: ImageCache
    ) {
        PageRenderer.render(
            snapshot: snapshot,
            region: region,
            scale: scale,
            into: bitmap,
            cache: cache,
            assets: PdfAssetBag()
        )
    }

    private func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return (Double(parts.seconds) + Double(parts.attoseconds) / 1e18) * 1000
    }

    private func imageBox(_ data: Data, kind: ImageKind, left: Double, top: Double, width: Double, height: Double) -> ImageBox {
        ImageBox(
            kind: kind,
            matrix: nil,
            legacy: LegacyFrame(left: left, top: top, right: left + width, bottom: top + height),
            payload: PayloadRef(XmlText(data.base64EncodedString()))
        )
    }

    private func solidPNG(width: Int, height: Int) -> Data {
        let bitmap = BitmapContext(width: width, height: height)!
        bitmap.context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
        bitmap.context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, bitmap.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private func tinyPDF() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 40, height: 18)
        let consumer = CGDataConsumer(data: data as CFMutableData)!
        let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 2, y: 2, width: 10, height: 2))
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
