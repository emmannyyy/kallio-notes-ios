import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import XoppFind

/// One line of text on a test page. `top` is from the top of the page, in points.
struct TestLine {
    var text: String
    var size: Double = 12
    var x: Double = 56
    var top: Double

    /// Where its glyphs are, allowing for ascenders and descenders.
    var area: CGRect {
        CGRect(x: x - 6, y: top - 4, width: 520, height: size * 1.25 + 8)
    }
}

let testPageSize = CGSize(width: 595, height: 842)

/// A heading and four lines of 12 pt body text.
let scanLines = [
    TestLine(text: "Elasticity of Demand", size: 20, top: 60),
    TestLine(text: "The price elasticity measures how quantity responds.", top: 110),
    TestLine(text: "Momentum is conserved when no external force acts.", top: 134),
    TestLine(text: "Photosynthesis converts light into chemical energy.", top: 158),
    TestLine(text: "Inflation reduces the purchasing power of money.", top: 182),
]

/// Draws the lines into a y-up context the size of the page.
func drawText(_ lines: [TestLine], in context: CGContext, pageHeight: Double) {
    for line in lines {
        let font = CTFontCreateWithName("Helvetica" as CFString, line.size, nil)
        let string = NSAttributedString(
            string: line.text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: line.x, y: pageHeight - line.top - Double(CTFontGetAscent(font)))
        CTLineDraw(CTLineCreateWithAttributedString(string), context)
    }
}

/// The lines as a "scan": a grayscale JPEG at 150 dpi.
func scanImage(_ lines: [TestLine], size: CGSize = testPageSize) throws -> CGImage {
    let scale = 150.0 / 72.0
    let context = try XCTUnwrap(CGContext(
        data: nil,
        width: Int(size.width * scale),
        height: Int(size.height * scale),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue
    ))
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    context.scaleBy(x: scale, y: scale)
    context.setFillColor(gray: 0, alpha: 1)
    drawText(lines, in: context, pageHeight: size.height)
    let image = try XCTUnwrap(context.makeImage())

    let data = NSMutableData()
    let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    let source = try XCTUnwrap(CGImageSourceCreateWithData(data, nil))
    return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
}

enum TestPage {
    /// Real text: has a text layer.
    case text([TestLine])
    /// A picture of text: no text layer.
    case scan([TestLine])
}

func writePdf(_ pages: [TestPage], to url: URL) throws {
    var box = CGRect(origin: .zero, size: testPageSize)
    let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
    for page in pages {
        context.beginPDFPage(nil)
        switch page {
        case .text(let lines):
            context.setFillColor(gray: 0, alpha: 1)
            drawText(lines, in: context, pageHeight: testPageSize.height)
        case .scan(let lines):
            context.draw(try scanImage(lines), in: box)
        }
        context.endPDFPage()
    }
    context.closePDF()
}
