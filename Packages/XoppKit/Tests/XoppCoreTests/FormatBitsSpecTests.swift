// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Acceptance tests 1-51 of the behaviour spec format-bits.md, plus a few extras.

import Darwin
import Foundation
import XCTest
@testable import XoppCore

private let red = Rgba(r: 255, g: 0, b: 0)
private let pngPayload = "iVBORw0KGgoAAAANSUhEUgAAAB4AAAAUCAYAAAA="
private let jpegPayload = "/9j/wAARCAAZACMDASIAAhEBAxEB"

private func m(_ xx: Double, _ yx: Double, _ xy: Double, _ yy: Double, _ x: Double, _ y: Double) -> Matrix {
    Matrix(xx: xx, yx: yx, xy: xy, yy: yy, x: x, y: y)
}

private let ps = m(2, 0, 0, 3, 1, 4)
private let rot = m(0, 1, -1, 0, 40, 40)

private func xml(_ element: XmlElement) -> String {
    String(decoding: serializeElement(element), as: UTF8.self)
}

private func textBoxValue(
    _ matrix: Matrix,
    size: Double = 12,
    color: Rgba = red,
    text: String = "A",
    wrap: Double? = nil,
    align: Align = .left,
    justify: Bool = false,
    url: String? = nil,
    fn: String? = nil,
    ts: String? = nil
) -> TextBox {
    TextBox(
        kind: .text, font: "Sans", size: size, color: color, matrix: matrix, text: text,
        wrap: wrap, align: align, justify: justify, url: url, fn: fn, ts: ts
    )
}

private func textXml(_ box: TextBox) -> String {
    xml(textToNode(box))
}

private func frame(
    _ l: Double, _ t: Double, _ r: Double, _ b: Double, _ w: Double? = nil, _ h: Double? = nil
) -> LegacyFrame {
    LegacyFrame(left: l, top: t, right: r, bottom: b, naturalWidth: w, naturalHeight: h)
}

private func imageValue(
    _ kind: ImageKind = .image,
    matrix: Matrix? = nil,
    legacy: LegacyFrame? = nil,
    payload: [String] = ["QQ=="],
    latex: String? = nil,
    attachment: String? = nil
) -> ImageBox {
    ImageBox(
        kind: kind, matrix: matrix, legacy: legacy,
        payload: PayloadRef(textNodes: payload.map { XmlText($0) }),
        latex: latex, attachment: attachment
    )
}

private func imageXml(
    _ kind: ImageKind = .image,
    matrix: Matrix? = nil,
    legacy: LegacyFrame? = nil,
    payload: [String] = ["QQ=="],
    latex: String? = nil,
    attachment: String? = nil
) -> String {
    xml(imageToNode(imageValue(
        kind, matrix: matrix, legacy: legacy, payload: payload, latex: latex, attachment: attachment
    )))
}

private func checks(_ matrix: Matrix) -> [Bool] {
    [isHomogeneousScaling(matrix), isPositiveScaling(matrix)]
}

/// Serialize a node, parse the bytes again and return the model element.
private func reread(_ node: XmlElement) throws -> Element {
    let document = try parseXml(serializeElement(node))
    return try parseElement(document.root)
}

final class FormatBitsSpecTests: XCTestCase {
    // MARK: Dash patterns

    func test01_emptyPatternHasNoValue() {
        XCTAssertNil(formatLineStyle([]))
    }

    func test02_namedPatterns() {
        XCTAssertEqual(formatLineStyle([6, 3]), "dash")
        XCTAssertEqual(formatLineStyle([0.5, 3]), "dot")
        XCTAssertEqual(formatLineStyle([6, 3, 0.5, 3]), "dashdot")
    }

    func test03_otherOrderAndOddCountAreCustom() {
        XCTAssertEqual(formatLineStyle([3, 6]), "cust: 3.00 6.00")
        XCTAssertEqual(formatLineStyle([6, 3, 0.5]), "cust: 6.00 3.00 0.50")
    }

    func test04_noTolerance() {
        XCTAssertEqual(formatLineStyle([6.0000001, 3]), "cust: 6.00 3.00")
    }

    func test05_repeatsAreCustom() {
        XCTAssertEqual(formatLineStyle([3]), "cust: 3.00")
        XCTAssertEqual(formatLineStyle([6, 3, 6, 3]), "cust: 6.00 3.00 6.00 3.00")
        XCTAssertEqual(formatLineStyle([0.5, 3, 0.5, 3]), "cust: 0.50 3.00 0.50 3.00")
    }

    func test06_twoDecimals() {
        XCTAssertEqual(formatLineStyle([1.5, 2.25]), "cust: 1.50 2.25")
        XCTAssertEqual(formatLineStyle([0.5, 4.52]), "cust: 0.50 4.52")
    }

    func test07_cRounding() {
        XCTAssertEqual(formatLineStyle([0.125, 2.675]), "cust: 0.12 2.67")
    }

    func test08_zerosAndNegatives() {
        XCTAssertEqual(formatLineStyle([0, 0]), "cust: 0.00 0.00")
        XCTAssertEqual(formatLineStyle([-0.0, -1]), "cust: -0.00 -1.00")
    }

    func test09_largeTinyAndNonFinite() {
        XCTAssertEqual(formatLineStyle([1000000.126, 1e-9]), "cust: 1000000.13 0.00")
        XCTAssertEqual(formatLineStyle([.nan, .infinity]), "cust: nan inf")
    }

    func testExtra_decimalPointIgnoresProcessLocale() throws {
        let previous = setlocale(LC_NUMERIC, nil).map { String(cString: $0) } ?? "C"
        defer { _ = setlocale(LC_NUMERIC, previous) }
        try XCTSkipIf(setlocale(LC_NUMERIC, "de_DE.UTF-8") == nil, "locale not installed")
        XCTAssertEqual(formatLineStyle([1234.5, 2]), "cust: 1234.50 2.00")
    }

    // MARK: Matrix classifications

    func test10_uniformScales() {
        for matrix in [Matrix.identity, m(2, 0, 0, 2, 0, 0), m(1e-12, 0, 0, 1e-12, 0, 0),
                       m(1, 0, 0, 1, .nan, .infinity)] {
            XCTAssertEqual(checks(matrix), [true, true], "\(matrix)")
        }
    }

    func test11_unequalScales() {
        XCTAssertEqual(checks(m(2, 0, 0, 3, 0, 0)), [false, true])
    }

    func test12_neither() {
        for matrix in [m(-1, 0, 0, -1, 0, 0), m(0, 0, 0, 0, 0, 0), m(-1, 0, 0, 1, 0, 0),
                       m(1, 0, 0, -1, 0, 0), m(1, 0, 0.5, 1, 0, 0), m(.nan, 0, 0, 1, 0, 0)] {
            XCTAssertEqual(checks(matrix), [false, false], "\(matrix)")
        }
    }

    func test13_offDiagonalInsideTolerance() {
        XCTAssertEqual(checks(m(1, 5e-9, -5e-9, 1, 0, 0)), [true, true])
    }

    func test14_offDiagonalAtOrOverTolerance() {
        XCTAssertEqual(checks(m(1, 2e-8, 0, 1, 0, 0)), [false, false])
        XCTAssertEqual(checks(m(1, 1e-8, 0, 1, 0, 0)), [false, false])
        XCTAssertEqual(checks(m(1, 0, -2e-8, 1, 0, 0)), [false, false])
    }

    func test15_diagonalTolerance() {
        XCTAssertEqual(checks(m(1, 0, 0, 1 + 5e-9, 0, 0)), [true, true])
        XCTAssertEqual(checks(m(1, 0, 0, 1 + 2e-8, 0, 0)), [false, true])
    }

    func testExtra_nanInAnyScaleEntryFailsBoth() {
        for matrix in [m(1, .nan, 0, 1, 0, 0), m(1, 0, .nan, 1, 0, 0), m(1, 0, 0, .nan, 0, 0)] {
            XCTAssertEqual(checks(matrix), [false, false], "\(matrix)")
        }
    }

    // MARK: Text nodes

    func test16_plainTextEscapedBySerializer() {
        let box = textBoxValue(m(1, 0, 0, 1, 10, 20.5), text: "Hello\nthere & co <b>")
        XCTAssertEqual(
            textXml(box),
            "<text font=\"Sans\" size=\"12\" x=\"10\" y=\"20.5\" color=\"#ff0000ff\">Hello\nthere &amp; co &lt;b&gt;</text>"
        )
    }

    func test17_uniformScaleFoldsIntoSize() {
        XCTAssertEqual(
            textXml(textBoxValue(m(2, 0, 0, 2, 3, 4))),
            ##"<text font="Sans" size="24" x="3" y="4" color="#ff0000ff">A</text>"##
        )
    }

    func test18_unequalScaleKeepsMatrix() {
        XCTAssertEqual(
            textXml(textBoxValue(m(2, 0, 0, 3, 3, 4))),
            ##"<text font="Sans" size="12" x="3" y="4" matrix="2 0 0 3 3 4" color="#ff0000ff">A</text>"##
        )
    }

    private var rotatedText: TextBox {
        textBoxValue(m(0, 1, -1, 0, 5, 6), wrap: 40, align: .center, justify: true, fn: "a.mp3", ts: "9")
    }

    func test19_rotationWithEveryOptionalAttribute() {
        XCTAssertEqual(
            textXml(rotatedText),
            ##"<text font="Sans" size="12" x="5" y="6" matrix="0 1 -1 0 5 6" color="#ff0000ff" wrap="40" align="center" justify="true" ts="9" fn="a.mp3">A</text>"##
        )
    }

    func test20_mirrored() {
        XCTAssertEqual(
            textXml(textBoxValue(m(-1, 0, 0, 1, 100, 50))),
            ##"<text font="Sans" size="12" x="100" y="50" matrix="-1 0 0 1 100 50" color="#ff0000ff">A</text>"##
        )
    }

    func test21_halfTurnWithScale() {
        XCTAssertEqual(
            textXml(textBoxValue(m(-2, 0, 0, -2, 1, 1))),
            ##"<text font="Sans" size="12" x="1" y="1" matrix="-2 0 0 -2 1 1" color="#ff0000ff">A</text>"##
        )
    }

    func test22_shear() {
        XCTAssertEqual(
            textXml(textBoxValue(m(1, 0, 0.5, 1, 0, 0))),
            ##"<text font="Sans" size="12" x="0" y="0" matrix="1 0 0.5 1 0 0" color="#ff0000ff">A</text>"##
        )
    }

    func test23_alphaForcedAndEmptyOptionalStrings() {
        let box = textBoxValue(
            .identity, size: 14.166666666, color: Rgba(r: 1, g: 171, b: 3, a: 10),
            wrap: 0, align: .right, fn: "", ts: ""
        )
        XCTAssertEqual(
            textXml(box),
            ##"<text font="Sans" size="14.166667" x="0" y="0" color="#01ab03ff" wrap="0" align="right" ts="" fn="">A</text>"##
        )
    }

    func test24_emptyTextNegativeZeroAndUrlIgnored() {
        let box = textBoxValue(m(1, 0, 0, 1, -0.0, 110.222815), text: "", url: "https://x")
        XCTAssertEqual(
            textXml(box),
            ##"<text font="Sans" size="12" x="0" y="110.22281" color="#ff0000ff"></text>"##
        )
    }

    func test25_eightSignificantDigits() {
        let box = textBoxValue(
            m(1.5, 0, 0, 1.5, 0.3333333333333333, 123456789.5), size: 11, wrap: 100.123456789
        )
        XCTAssertEqual(
            textXml(box),
            ##"<text font="Sans" size="16.5" x="0.33333333" y="1.2345679e+08" color="#ff0000ff" wrap="100.12346">A</text>"##
        )
    }

    func test26_insideToleranceDropsMatrix() {
        XCTAssertEqual(
            textXml(textBoxValue(m(1.000000005, 5e-9, 0, 1, 2, 3))),
            ##"<text font="Sans" size="12" x="2" y="3" color="#ff0000ff">A</text>"##
        )
    }

    func test27_negativeWrap() {
        XCTAssertEqual(
            textXml(textBoxValue(.identity, wrap: -5)),
            ##"<text font="Sans" size="12" x="0" y="0" color="#ff0000ff" wrap="-5">A</text>"##
        )
    }

    func testExtra_linkBoxGoesToLinkWriter() {
        let box = TextBox(kind: .link, font: "Sans", size: 12, color: red, matrix: .identity, text: "A", url: "u")
        XCTAssertEqual(textToNode(box).name, "link")
    }

    // MARK: Image and teximage nodes

    func test28_positiveScaleWithStoredSize() {
        XCTAssertEqual(
            imageXml(matrix: ps, legacy: frame(9, 9, 9, 9, 10, 5)),
            #"<image left="1" top="4" right="21" bottom="19" natural_size="10 5">QQ==</image>"#
        )
    }

    func test29_fractionalPositiveScale() {
        XCTAssertEqual(
            imageXml(matrix: m(0.5, 0, 0, 0.25, 0.1, 0.2), legacy: frame(0, 0, 0, 0, 3, 7)),
            #"<image left="0.1" top="0.2" right="1.6" bottom="1.95" natural_size="3 7">QQ==</image>"#
        )
    }

    func test30_rotationWithStoredSize() {
        XCTAssertEqual(
            imageXml(matrix: rot, legacy: frame(0, 0, 0, 0, 8, 6)),
            #"<image left="34" top="40" right="40" bottom="48" natural_size="8 6" matrix="0 1 -1 0 40 40">QQ==</image>"#
        )
    }

    func test31_rotationWithoutAnySize() {
        XCTAssertEqual(imageXml(matrix: rot), #"<image matrix="0 1 -1 0 40 40">QQ==</image>"#)
    }

    func test32_sizeFromPayloadHeader() {
        XCTAssertEqual(
            imageXml(matrix: rot, payload: [pngPayload]),
            "<image left=\"20\" top=\"40\" right=\"40\" bottom=\"70\" natural_size=\"30 20\" matrix=\"0 1 -1 0 40 40\">\(pngPayload)</image>"
        )
        XCTAssertEqual(
            imageXml(matrix: rot, payload: [jpegPayload]),
            "<image left=\"15\" top=\"40\" right=\"40\" bottom=\"75\" natural_size=\"35 25\" matrix=\"0 1 -1 0 40 40\">\(jpegPayload)</image>"
        )
    }

    func test33_positiveScaleWithoutStoredSizeKeepsMatrix() {
        XCTAssertEqual(
            imageXml(matrix: ps, payload: [pngPayload]),
            "<image left=\"1\" top=\"4\" right=\"61\" bottom=\"64\" natural_size=\"30 20\" matrix=\"2 0 0 3 1 4\">\(pngPayload)</image>"
        )
        XCTAssertEqual(imageXml(matrix: ps), #"<image matrix="2 0 0 3 1 4">QQ==</image>"#)
    }

    func test34_mirrored() {
        XCTAssertEqual(
            imageXml(matrix: m(-1, 0, 0, 1, 100, 10), legacy: frame(0, 0, 0, 0, 20, 10)),
            #"<image left="80" top="10" right="100" bottom="20" natural_size="20 10" matrix="-1 0 0 1 100 10">QQ==</image>"#
        )
    }

    func test35_sheared() {
        XCTAssertEqual(
            imageXml(matrix: m(1, 0, 0.5, 1, 0, 0), legacy: frame(0, 0, 0, 0, 20, 10)),
            #"<image left="0" top="0" right="25" bottom="10" natural_size="20 10" matrix="1 0 0.5 1 0 0">QQ==</image>"#
        )
    }

    func test36_fortyFiveDegrees() {
        let c = 0.7071067811865476
        XCTAssertEqual(
            imageXml(matrix: m(c, c, -c, c, 100, 100), legacy: frame(0, 0, 0, 0, 10, 10)),
            #"<image left="92.928932" top="100" right="107.07107" bottom="114.14214" natural_size="10 10" matrix="0.70710678 0.70710678 -0.70710678 0.70710678 100 100">QQ==</image>"#
        )
    }

    func test37_unusableStoredSizeSuppressesFrame() {
        let onlyMatrix = "<image matrix=\"2 0 0 3 1 4\">\(pngPayload)</image>"
        XCTAssertEqual(imageXml(matrix: ps, legacy: frame(0, 0, 0, 0, 0, 5), payload: [pngPayload]), onlyMatrix)
        XCTAssertEqual(imageXml(matrix: ps, legacy: frame(0, 0, 0, 0, .nan, 5), payload: [pngPayload]), onlyMatrix)
        XCTAssertEqual(
            imageXml(matrix: rot, legacy: frame(0, 0, 0, 0, -4, 5), payload: [pngPayload]),
            "<image matrix=\"0 1 -1 0 40 40\">\(pngPayload)</image>"
        )
    }

    func test38_halfStoredSizeFallsBackToPayload() {
        XCTAssertEqual(
            imageXml(matrix: ps, legacy: frame(0, 0, 0, 0, 10, nil), payload: [pngPayload]),
            "<image left=\"1\" top=\"4\" right=\"61\" bottom=\"64\" natural_size=\"30 20\" matrix=\"2 0 0 3 1 4\">\(pngPayload)</image>"
        )
    }

    func test39_legacyFrameWithSize() {
        XCTAssertEqual(
            imageXml(legacy: frame(12, 30, 92, 70, 160, 80)),
            #"<image left="12" top="30" right="92" bottom="70" natural_size="160 80">QQ==</image>"#
        )
    }

    func test40_legacyFrameIsNotNormalised() {
        XCTAssertEqual(
            imageXml(legacy: frame(92, 70, 12, 30)),
            #"<image left="92" top="70" right="12" bottom="30">QQ==</image>"#
        )
    }

    func test41_legacyFrameWithUnusableSize() {
        let expected = #"<image left="1" top="2" right="3" bottom="4">QQ==</image>"#
        XCTAssertEqual(imageXml(legacy: frame(1, 2, 3, 4, 0, 80)), expected)
        XCTAssertEqual(imageXml(legacy: frame(1, 2, 3, 4, 10, nil)), expected)
    }

    func test42_noGeometry() {
        XCTAssertEqual(imageXml(), "<image>QQ==</image>")
        XCTAssertEqual(imageXml(payload: []), "<image></image>")
    }

    func test43_severalPayloadNodesAndAttachment() {
        let node = imageToNode(imageValue(legacy: frame(1, 2, 3, 4), payload: ["QU", "JD"], attachment: "bg.png"))
        XCTAssertEqual(
            xml(node),
            #"<image left="1" top="2" right="3" bottom="4">QUJD<attachment path="bg.png"/></image>"#
        )
        XCTAssertEqual(node.children.count, 3)
        guard node.children.count == 3,
              case .text(let first) = node.children[0],
              case .text(let second) = node.children[1],
              case .element(let attachment) = node.children[2] else {
            return XCTFail("expected two text children and one element")
        }
        XCTAssertEqual(first.text, "QU")
        XCTAssertEqual(second.text, "JD")
        XCTAssertEqual(attachment.name, "attachment")
    }

    func test44_attachmentWithoutPayload() {
        XCTAssertEqual(
            imageXml(legacy: frame(1, 2, 3, 4), payload: [], attachment: "a&b \"c\".png"),
            #"<image left="1" top="2" right="3" bottom="4"><attachment path="a&amp;b &quot;c&quot;.png"/></image>"#
        )
    }

    func test45_teximageLatexAttributeFirst() {
        XCTAssertEqual(
            imageXml(.teximage, legacy: frame(14.5, 15, 44.5, 33, 40, 16), latex: "x^2\n+1 <\"&"),
            #"<teximage text="x^2&#10;+1 &lt;&quot;&amp;" left="14.5" top="15" right="44.5" bottom="33" natural_size="40 16">QQ==</teximage>"#
        )
    }

    func test46_textAttributeOnlyForTeximage() {
        XCTAssertEqual(imageXml(.teximage), #"<teximage text="">QQ==</teximage>"#)
        XCTAssertEqual(imageXml(.image, latex: "ignored"), "<image>QQ==</image>")
    }

    func test47_teximagePositiveScale() {
        XCTAssertEqual(
            imageXml(.teximage, matrix: ps, legacy: frame(0, 0, 0, 0, 10, 5), latex: "a"),
            #"<teximage text="a" left="1" top="4" right="21" bottom="19" natural_size="10 5">QQ==</teximage>"#
        )
    }

    func test48_teximageRotatedWithAttachment() {
        XCTAssertEqual(
            imageXml(.teximage, matrix: rot, legacy: frame(0, 0, 0, 0, 8, 8), latex: "b", attachment: "f.pdf"),
            #"<teximage text="b" left="32" top="40" right="40" bottom="48" natural_size="8 8" matrix="0 1 -1 0 40 40">QQ==<attachment path="f.pdf"/></teximage>"#
        )
    }

    func test49_whiteSpacePayloadKept() {
        XCTAssertEqual(
            imageXml(matrix: rot, payload: ["   \n "]),
            "<image matrix=\"0 1 -1 0 40 40\">   \n </image>"
        )
    }

    func test50_sourceBackedPayloadStaysSourceBacked() throws {
        // One box with a frame, one with a matrix and no stored size (the payload header is read).
        let sources = [
            "<image left=\"1\" top=\"2\" right=\"3\" bottom=\"4\">\(pngPayload)</image>",
            "<image matrix=\"0 1 -1 0 40 40\">\(pngPayload)</image>",
        ]
        for source in sources {
            let document = try parseXml(source)
            guard case .image(let box) = try parseElement(document.root) else {
                return XCTFail("not an image")
            }
            let original = try XCTUnwrap(box.payload.textNode)
            XCTAssertTrue(original.holdsSourceRange)

            let node = imageToNode(box)
            guard case .text(let copy)? = node.children.first else {
                return XCTFail("no text child")
            }
            XCTAssertFalse(copy === original)
            XCTAssertTrue(original.holdsSourceRange)
            XCTAssertTrue(copy.holdsSourceRange)
        }
    }

    // MARK: Round trip

    func test51_roundTrip() throws {
        let source = rotatedText
        guard case .text(let text) = try reread(textToNode(source)) else {
            return XCTFail("not a text")
        }
        XCTAssertEqual(text.text, source.text)
        XCTAssertEqual(text.matrix, source.matrix)
        XCTAssertEqual(text.wrap, source.wrap)
        XCTAssertEqual(text.align, source.align)
        XCTAssertEqual(text.justify, source.justify)
        XCTAssertEqual(text.ts, source.ts)
        XCTAssertEqual(text.fn, source.fn)

        let rotated = imageValue(matrix: rot, legacy: frame(0, 0, 0, 0, 8, 6))
        guard case .image(let image) = try reread(imageToNode(rotated)) else {
            return XCTFail("not an image")
        }
        XCTAssertEqual(image.matrix, rot)
        XCTAssertNil(image.legacy)

        let framed = imageValue(legacy: frame(12, 30, 92, 70, 160, 80))
        guard case .image(let old) = try reread(imageToNode(framed)) else {
            return XCTFail("not an image")
        }
        XCTAssertNil(old.matrix)
        XCTAssertEqual(old.legacy, framed.legacy)
    }
}
