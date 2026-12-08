import Foundation
import XCTest
@testable import KallioKit

final class PageCodecTests: XCTestCase {
    private let pageID = "0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55"

    // MARK: Helpers

    private func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    private func varint(_ value: UInt64) -> [UInt8] {
        var v = value
        var out: [UInt8] = []
        while v >= 0x80 {
            out.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        out.append(UInt8(v))
        return out
    }

    private func le64(_ value: UInt64) -> [UInt8] {
        (0..<8).map { UInt8((value >> (8 * UInt64($0))) & 0xFF) }
    }

    private func workedExampleStroke() -> KStroke {
        KStroke(
            tool: 0,
            toolName: "",
            color: 0x000000FF,
            width: 1410,
            points: [10000, 20000, 10150, 20225, 10400, 20300],
            pressure: nil,
            fill: nil,
            cap: 0,
            dashes: [],
            shape: "",
            xoppTs: "",
            xoppFn: ""
        )
    }

    private func workedExamplePage() -> KPageContent {
        KPageContent(
            pageId: pageID,
            layers: [
                KLayer(
                    id: 0x1111111111111111,
                    name: "",
                    hidden: false,
                    elements: [
                        KElement(id: 0x2222222222222222, body: .stroke(workedExampleStroke())),
                    ]
                ),
            ]
        )
    }

    /// A page whose single stroke message is exactly `payload`.
    private func pageWithStrokePayload(_ payload: [UInt8]) -> Data {
        var element: [UInt8] = [0x09] + le64(0x2222222222222222)
        element += [0x12] + varint(UInt64(payload.count)) + payload
        var layer: [UInt8] = [0x09] + le64(0x1111111111111111)
        layer += [0x22] + varint(UInt64(element.count)) + element
        let pageBytes = Array(pageID.utf8)
        var page: [UInt8] = [0x0A] + varint(UInt64(pageBytes.count)) + pageBytes
        page += [0x12] + varint(UInt64(layer.count)) + layer
        return Data(page)
    }

    private func assertCorrupt(_ raw: [UInt8], _ label: String) {
        XCTAssertThrowsError(try KallioPageCodec.decode(Data(raw)), label) { error in
            guard let formatError = error as? KallioFormatError else {
                return XCTFail("\(label): wrong error \(error)")
            }
            guard case .corruptPage = formatError else {
                return XCTFail("\(label): expected corruptPage, got \(formatError)")
            }
        }
    }

    // MARK: 1

    func testWorkedExample() throws {
        let page = workedExamplePage()
        let encoded = KallioPageCodec.encode(page)
        let expected = "0A 24 30 64 34 66 37 61 33 30 2D 35 63 31 65 2D 34 62 39 61 2D 38 66 36 32 2D 32 62 39 65 "
            + "31 64 37 63 34 61 35 35 12 2E 09 11 11 11 11 11 11 11 11 22 23 09 22 22 22 22 22 22 22 22 "
            + "12 18 1D FF 00 00 00 20 82 0B 2A 0E A0 9C 01 C0 B8 02 AC 02 C2 03 F4 03 96 01"
        XCTAssertEqual(hex([UInt8](encoded)), expected)
        XCTAssertEqual(try KallioPageCodec.decode(encoded), page)
    }

    // MARK: 2

    func testRoundTripEverything() throws {
        let pressureStroke = KStroke(
            tool: 0,
            toolName: "",
            color: 0x11223344,
            width: 2000,
            points: [10000, 20000, 9500, 19500, 9000, 19000, 8500, 18500],
            pressure: [500, 600, 700],
            fill: 128,
            cap: 2,
            dashes: [],
            shape: "curve",
            xoppTs: "2026-01-01",
            xoppFn: "fn"
        )
        let highlighter = KStroke(
            tool: 1,
            color: 0xFFFF0080,
            width: 3000,
            points: [0, 0, 100, 100],
            fill: 0
        )
        let dashed = KStroke(
            color: 0x00FF00FF,
            width: 1500,
            points: [500, 500, 1500, 1500],
            dashes: [6000, 3000],
            shape: "arrow"
        )
        let magic = KStroke(
            tool: 7,
            toolName: "magic",
            color: 0x0000FFFF,
            width: 800,
            points: [-5000, -6000, -4500, -5500]
        )
        let text = KText(
            text: "Ünïcödé 数学 🙂",
            font: "Sans",
            size: 12.5,
            color: 0x000000FF,
            matrix: KMatrix(xx: 1, yx: 0, xy: 0, yy: 1, x: 10.25, y: 20.5),
            wrap: 0,
            align: 2,
            justify: true,
            link: true,
            url: "https://example.com/a?b=c",
            xoppTs: "ts",
            xoppFn: "fn"
        )
        let matrixImage = KImage(
            asset: "9b74c9897bac770ffc029102a200c5de3a0c8e1b6e2f1ea5d7fd3ad6c4f1e3b0",
            matrix: KMatrix(xx: 2, yx: 0, xy: 0, yy: 2, x: 1.5, y: -2.5)
        )
        let frameImage = KImage(
            frame: KFrame(left: 1, top: 2, right: 3, bottom: 4, naturalWidth: 100, naturalHeight: 200)
        )
        let latexImage = KImage(
            asset: "abc",
            matrix: .identity,
            latex: "\\frac{a}{b}",
            xoppAttachment: "attachments/x.png"
        )
        let foreign = KForeign(format: "xopp-xml", data: Data("<audio/>".utf8))

        let page = KPageContent(
            pageId: pageID,
            layers: [
                KLayer(
                    id: 1,
                    name: "",
                    hidden: false,
                    elements: [
                        KElement(id: 10, body: .stroke(pressureStroke)),
                        KElement(id: 11, body: .stroke(highlighter)),
                        KElement(id: 12, body: .stroke(dashed)),
                        KElement(id: 13, body: .stroke(magic)),
                    ]
                ),
                KLayer(
                    id: 2,
                    name: "Tape",
                    hidden: true,
                    elements: [
                        KElement(id: 20, body: .text(text)),
                        KElement(id: 21, body: .image(matrixImage)),
                        KElement(id: 22, body: .image(frameImage)),
                        KElement(id: 23, body: .image(latexImage)),
                        KElement(id: 24, body: .foreign(foreign)),
                    ]
                ),
            ]
        )

        let encoded = KallioPageCodec.encode(page)
        XCTAssertEqual(try KallioPageCodec.decode(encoded), page)
        XCTAssertEqual(KallioPageCodec.encode(try KallioPageCodec.decode(encoded)), encoded)
    }

    // MARK: 3

    func testUnknownFieldsPreserved() throws {
        let canonical = [UInt8](KallioPageCodec.encode(workedExamplePage()))
        XCTAssertEqual(canonical.count, 86)

        let strokeUnknown: [UInt8] = [0xF8, 0x06, 0x2A, 0x82, 0x07, 0x03, 0x61, 0x62, 0x63]
        let pageUnknown: [UInt8] = [0xA2, 0x06, 0x02, 0x08, 0x01]

        var patched = Array(canonical[0..<61])
        patched[39] = 0x37 // layer length 46 → 55
        patched[50] = 0x2C // element length 35 → 44
        patched.append(0x21) // stroke length 24 → 33
        patched.append(contentsOf: canonical[62..<86])
        patched.append(contentsOf: strokeUnknown)
        patched.append(contentsOf: pageUnknown)

        let decoded = try KallioPageCodec.decode(Data(patched))
        XCTAssertEqual(decoded.pageId, pageID)
        XCTAssertEqual(decoded.unknown, Data(pageUnknown))
        XCTAssertEqual(decoded.layers.count, 1)
        XCTAssertTrue(decoded.layers[0].unknown.isEmpty)
        XCTAssertEqual(decoded.layers[0].elements.count, 1)
        XCTAssertTrue(decoded.layers[0].elements[0].unknown.isEmpty)
        var expectedStroke = workedExampleStroke()
        expectedStroke.unknown = Data(strokeUnknown)
        XCTAssertEqual(decoded.layers[0].elements[0].body, .stroke(expectedStroke))
        XCTAssertEqual([UInt8](KallioPageCodec.encode(decoded)), patched)
    }

    // MARK: 4

    func testUnpackedAndSplitRepeated() throws {
        let expected = workedExampleStroke()

        // Six unpacked wire-type-0 fields: 28 <zig-zag varint>.
        var unpacked: [UInt8] = []
        for value in [20000, 40000, 300, 450, 500, 150] {
            unpacked += [0x28] + varint(UInt64(value))
        }
        let unpackedPage = try KallioPageCodec.decode(pageWithStrokePayload(unpacked))
        guard case .stroke(let unpackedStroke) = unpackedPage.layers[0].elements[0].body else {
            return XCTFail("expected a stroke")
        }
        XCTAssertEqual(unpackedStroke.points, expected.points)
        XCTAssertEqual(unpackedStroke, KStroke(points: expected.points))

        // Two packed runs concatenate: 2A 02 <a> <b> twice.
        let split: [UInt8] = [0x2A, 0x02, 0x14, 0x28, 0x2A, 0x02, 0x14, 0x28]
        let splitPage = try KallioPageCodec.decode(pageWithStrokePayload(split))
        guard case .stroke(let splitStroke) = splitPage.layers[0].elements[0].body else {
            return XCTFail("expected a stroke")
        }
        XCTAssertEqual(splitStroke.points, [10, 20, 20, 40])

        // The same four values in one packed run give the same points.
        let packed: [UInt8] = [0x2A, 0x04, 0x14, 0x28, 0x14, 0x28]
        let packedPage = try KallioPageCodec.decode(pageWithStrokePayload(packed))
        guard case .stroke(let packedStroke) = packedPage.layers[0].elements[0].body else {
            return XCTFail("expected a stroke")
        }
        XCTAssertEqual(packedStroke.points, splitStroke.points)
    }

    // MARK: 5

    func testCanonicalOmitsDefaults() throws {
        let element = KElement(id: 1, body: .stroke(KStroke()))
        let page = KPageContent(layers: [KLayer(elements: [element])])
        XCTAssertEqual(
            hex([UInt8](KallioPageCodec.encode(page))),
            "12 0D 22 0B 09 01 00 00 00 00 00 00 00 12 00"
        )
        XCTAssertEqual(
            hex([UInt8](KallioPageCodec.encode(KPageContent(layers: [KLayer()])))),
            "12 00"
        )
    }

    // MARK: 6

    func testRejectsBadInput() throws {
        assertCorrupt([0x0B], "wire type 3 key")
        assertCorrupt([0x08, 0xFF], "truncated varint")
        assertCorrupt([0x0A, 0x05, 0x61], "length past the end")
        assertCorrupt([0x00, 0x00], "field number 0")
        assertCorrupt(Array(repeating: 0x80, count: 11), "11-byte varint")
        assertCorrupt([0x0A, 0x01, 0xFF], "invalid UTF-8 page id")

        // Two Int32.max deltas: the running sum leaves the signed 32-bit range.
        let overflowing: [UInt8] = [0x2A, 0x0C, 0xFE, 0xFF, 0xFF, 0xFF, 0x0F, 0xFE, 0xFF, 0xFF, 0xFF, 0x0F]
        XCTAssertThrowsError(try KallioPageCodec.decode(pageWithStrokePayload(overflowing))) { error in
            guard let formatError = error as? KallioFormatError else {
                return XCTFail("wrong error \(error)")
            }
            guard case .corruptPage = formatError else {
                return XCTFail("expected corruptPage, got \(formatError)")
            }
        }
    }

    // MARK: Quantisation (spec §4.2)

    func testQuantisation() {
        XCTAssertEqual(KallioQuant.centi(100), 10000)
        XCTAssertEqual(KallioQuant.centi(0.125), 13)
        XCTAssertEqual(KallioQuant.centi(-0.125), -13)
        XCTAssertEqual(KallioQuant.centi(1.005), Int32((1.005 * 100).rounded()))
        XCTAssertEqual(KallioQuant.centi(.nan), 0)
        XCTAssertEqual(KallioQuant.centi(.infinity), 0)
        XCTAssertEqual(KallioQuant.centi(1e12), 1_073_741_824)
        XCTAssertEqual(KallioQuant.centi(-1e12), -1_073_741_824)
        XCTAssertEqual(KallioQuant.milli(1.41), 1410)
        XCTAssertEqual(KallioQuant.fromCenti(10150), 101.5)
        XCTAssertEqual(KallioQuant.fromMilli(1410), 1.41)
    }

    // MARK: 7

    func testPressureCountLeftToCaller() throws {
        let stroke = KStroke(
            color: 0x000000FF,
            width: 1000,
            points: [100, 200, 300, 400, 500, 600, 700, 800],
            pressure: [500]
        )
        let page = KPageContent(
            pageId: pageID,
            layers: [KLayer(id: 1, elements: [KElement(id: 2, body: .stroke(stroke))])]
        )
        let decoded = try KallioPageCodec.decode(KallioPageCodec.encode(page))
        guard case .stroke(let decodedStroke) = decoded.layers[0].elements[0].body else {
            return XCTFail("expected a stroke")
        }
        XCTAssertEqual(decodedStroke.points.count, 8)
        XCTAssertEqual(decodedStroke.pressure, [500])
        XCTAssertEqual(decodedStroke, stroke)
    }

    // MARK: 8

    func testDecodePerformance() throws {
        var state: UInt64 = 0x1234_5678_9ABC_DEF0
        func nextDelta() -> Int32 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int32(truncatingIfNeeded: (state >> 33) & 0x3F) - 32
        }

        var elements: [KElement] = []
        elements.reserveCapacity(5000)
        for index in 0..<5000 {
            var points: [Int32] = []
            points.reserveCapacity(200)
            var x: Int32 = 1000
            var y: Int32 = 2000
            for _ in 0..<100 {
                x += nextDelta()
                y += nextDelta()
                points.append(x)
                points.append(y)
            }
            elements.append(KElement(id: UInt64(index + 1), body: .stroke(KStroke(points: points))))
        }
        let page = KPageContent(pageId: pageID, layers: [KLayer(id: 1, elements: elements)])
        let data = KallioPageCodec.encode(page)

        _ = try KallioPageCodec.decode(data) // warm up

        let clock = ContinuousClock()
        var best = Duration.seconds(1000)
        var sink = 0
        for _ in 0..<5 {
            let start = clock.now
            let decoded = try KallioPageCodec.decode(data)
            let elapsed = start.duration(to: clock.now)
            sink &+= decoded.layers.count
            if elapsed < best { best = elapsed }
        }
        XCTAssertEqual(sink, 5)

        let milliseconds = Double(best.components.seconds) * 1000
            + Double(best.components.attoseconds) / 1e15
        print(String(format: "kallio decode 500k points: %.2f ms", milliseconds))
        #if !DEBUG
        XCTAssertLessThan(milliseconds, 15.0)
        #endif
    }
}
