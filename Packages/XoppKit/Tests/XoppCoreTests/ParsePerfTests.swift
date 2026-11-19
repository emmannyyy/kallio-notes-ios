import Foundation
import XCTest
@testable import XoppCore

/// One release-mode check: 100 pages × 500 strokes and a 5 MB image, generated in memory.
final class ParsePerfTests: XCTestCase {
    func testLargeDocumentParsesUnderOneAndAHalfSeconds() throws {
        let data = largeDocument()
        XCTAssertGreaterThanOrEqual(data.count, 20_000_000)
        XCTAssertLessThan(data.count, 25_000_000)

        let clock = ContinuousClock()
        let started = clock.now
        let document = try readXopp(data)
        let elapsed = clock.now - started
        let seconds = seconds(elapsed)
        print(String(format: "m2a perf %.3f s (%d bytes)", seconds, data.count))

        XCTAssertEqual(document.pages.count, 100)
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 501)
        XCTAssertEqual(document.pages[1].layers[0].elements.count, 500)
        guard case .image(let image) = document.pages[0].layers[0].elements[0] else {
            return XCTFail("expected the image")
        }
        let payload = try XCTUnwrap(image.payload.textNode)
        XCTAssertTrue(payload.holdsSourceRange)
        XCTAssertEqual(payload.sourceByteCount, 5_000_000)
        let stroke = try XCTUnwrap(document.pages[99].layers[0].elements.last?.stroke)
        XCTAssertEqual(stroke.points.count, 23)
        XCTAssertEqual(stroke.points[0].x, 12.5)
        XCTAssertEqual(stroke.points[0].z, noPressure)

        #if DEBUG
        let limit = Duration.seconds(45)
        #else
        let limit = Duration.milliseconds(1500)
        #endif
        XCTAssertLessThan(elapsed, limit, String(format: "parsed in %.3f s", seconds))
    }

    private func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

/// About 20 MB: the image payload is 5 MB of `A`, and each stroke carries a few hundred bytes of points.
private func largeDocument() -> Data {
    let pair = Data("12.5 34.25 ".utf8)
    var body = Data()
    body.reserveCapacity(256)
    while body.count < 253 {
        body.append(pair)
    }
    var stroke = Data()
    stroke.reserveCapacity(body.count + 80)
    stroke.append(contentsOf: "<stroke tool=\"pen\" color=\"#3333ccff\" width=\"1.41\">".utf8)
    stroke.append(body)
    stroke.append(contentsOf: "</stroke>\n".utf8)

    let payload = Data(repeating: 0x41, count: 5_000_000)
    var data = Data()
    data.reserveCapacity(22_000_000)
    data.append(contentsOf: "<?xml version=\"1.0\" standalone=\"no\"?>\n<xournal creator=\"perf\" fileversion=\"4\">\n<title>perf</title>\n".utf8)
    let pageOpen = Data("<page width=\"595.275591\" height=\"841.889764\">\n<background type=\"solid\" color=\"#ffffffff\" style=\"plain\"/>\n<layer>\n".utf8)
    let pageClose = Data("</layer>\n</page>\n".utf8)
    let imageOpen = Data("<image left=\"0\" top=\"0\" right=\"10\" bottom=\"10\">".utf8)
    let imageClose = Data("</image>\n".utf8)
    for page in 0..<100 {
        data.append(pageOpen)
        if page == 0 {
            data.append(imageOpen)
            data.append(payload)
            data.append(imageClose)
        }
        for _ in 0..<500 {
            data.append(stroke)
        }
        data.append(pageClose)
    }
    data.append(contentsOf: "</xournal>\n".utf8)
    return data
}
