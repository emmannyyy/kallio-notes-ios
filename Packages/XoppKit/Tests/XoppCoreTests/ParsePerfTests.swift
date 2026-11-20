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
        let seconds = durationSeconds(elapsed)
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

    /// The plain perf document is 5 MB of `A`, which gzips to almost nothing.
    /// This one is random base64, so inflate has to produce the real size.
    func testGzippedRandomPayloadParses() throws {
        let payload = randomBase64(count: 5_000_000)
        var xml = Data()
        xml.reserveCapacity(payload.count + 512)
        xml.append(contentsOf: "<?xml version=\"1.0\" standalone=\"no\"?>\n<xournal creator=\"perf\" fileversion=\"4\">\n<title>perf</title>\n".utf8)
        xml.append(contentsOf: "<page width=\"595\" height=\"842\">\n<background type=\"solid\" color=\"#ffffffff\" style=\"plain\"/>\n<layer>\n<image left=\"0\" top=\"0\" right=\"10\" bottom=\"10\">".utf8)
        xml.append(payload)
        xml.append(contentsOf: "</image>\n</layer>\n</page>\n</xournal>\n".utf8)
        let gzipped = try encodeXopp(xml)
        XCTAssertGreaterThan(gzipped.count, 1_000_000)

        let clock = ContinuousClock()
        let started = clock.now
        let document = try readXopp(gzipped)
        let seconds = durationSeconds(clock.now - started)
        print(String(format: "m2a gzip perf %.3f s (%d gzip bytes)", seconds, gzipped.count))

        guard case .image(let image) = document.pages[0].layers[0].elements[0] else {
            return XCTFail("expected the image")
        }
        let node = try XCTUnwrap(image.payload.textNode)
        XCTAssertTrue(node.holdsSourceRange)
        XCTAssertEqual(node.sourceByteCount, payload.count)
        let decoded = try XCTUnwrap(image.payload.decodedData())
        XCTAssertGreaterThan(decoded.count, 1_000_000)
        XCTAssertTrue(node.holdsSourceRange)

        #if DEBUG
        let limit = Duration.seconds(45)
        #else
        let limit = Duration.seconds(3)
        #endif
        XCTAssertLessThan(clock.now - started, limit, String(format: "gunzipped in %.3f s", seconds))
    }

    /// 300 plain pages, generated in memory and dropped when the test returns.
    func testThreeHundredPagesParse() throws {
        let data = plainPages(300)
        let clock = ContinuousClock()
        let started = clock.now
        let document = try readXopp(data)
        let elapsed = clock.now - started
        let seconds = durationSeconds(elapsed)
        print(String(format: "m6a parse 300 pages %.3f s (%d bytes)", seconds, data.count))
        XCTAssertEqual(document.pages.count, 300)
        XCTAssertEqual(document.pages[299].layers[0].elements.count, 1)
        #if DEBUG
        let limit = Duration.seconds(20)
        #else
        let limit = Duration.milliseconds(800)
        #endif
        XCTAssertLessThan(elapsed, limit, String(format: "parsed in %.3f s", seconds))
    }

    private func durationSeconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

private func plainPages(_ count: Int) -> Data {
    var data = Data()
    data.reserveCapacity(count * 220 + 160)
    data.append(contentsOf: "<?xml version=\"1.0\" standalone=\"no\"?>\n<xournal creator=\"perf\" fileversion=\"4\">\n<title>perf</title>\n".utf8)
    let page = Data("<page width=\"595\" height=\"842\"><background type=\"solid\" color=\"#ffffffff\" style=\"plain\"/><layer><stroke tool=\"pen\" color=\"#000000ff\" width=\"1\">10 12 22 14</stroke></layer></page>\n".utf8)
    for _ in 0..<count {
        data.append(page)
    }
    data.append(contentsOf: "</xournal>\n".utf8)
    return data
}

private func randomBase64(count: Int) -> Data {
    var rng = SplitMix64(state: 0xC0FFEE)
    let rawCount = count / 4 * 3
    var raw = Data(count: rawCount)
    raw.withUnsafeMutableBytes { buffer in
        let bytes = buffer.bindMemory(to: UInt8.self)
        var index = 0
        while index + 8 <= bytes.count {
            let value = rng.next()
            for shift in 0..<8 {
                bytes[index + shift] = UInt8(truncatingIfNeeded: value >> (shift * 8))
            }
            index += 8
        }
        while index < bytes.count {
            bytes[index] = UInt8(truncatingIfNeeded: rng.next())
            index += 1
        }
    }
    return Data(raw.base64EncodedString().utf8)
}

private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// About 20 MB: the image payload is 5 MB of `A`, and each stroke carries a few hundred bytes of points.
func largeDocument() -> Data {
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
