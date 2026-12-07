import CoreGraphics
import CoreText
import Foundation
import PDFKit
import XCTest
import XoppCore

/// Test PDFs drawn with CoreText, and pages parsed from .xopp XML.
enum FindFixtures {
    static let pageSize = CGSize(width: 595, height: 842)

    /// One PDF page per entry; each line is drawn at (72, top + row × 40) from the top-left, 18 pt.
    static func pdf(_ pages: [[String]], fontSize: CGFloat = 18, top: CGFloat = 96, leading: CGFloat = 40) -> Data {
        let data = NSMutableData()
        var media = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &media, nil) else { return Data() }
        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributes = [kCTFontAttributeName as NSAttributedString.Key: font]
        for lines in pages {
            context.beginPDFPage(nil)
            for (row, line) in lines.enumerated() {
                let text = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes))
                context.textPosition = CGPoint(x: 72, y: pageSize.height - top - CGFloat(row) * leading)
                CTLineDraw(text, context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// Pages of a .xopp: `pdfPage` (1-based) gives a PDF background; each text is (x, y, string).
    static func pages(_ specs: [(pdfPage: Int?, texts: [(Double, Double, String)])]) throws -> [Page] {
        let body = specs.map { spec -> String in
            let background = spec.pdfPage.map { "<background type=\"pdf\" domain=\"absolute\" filename=\"a.pdf\" pageno=\"\($0)\"/>" }
                ?? "<background type=\"solid\" color=\"#ffffffff\" style=\"plain\"/>"
            let texts = spec.texts.map {
                "<text font=\"Sans\" size=\"12\" x=\"\($0.0)\" y=\"\($0.1)\" color=\"#000000ff\">\($0.2)</text>"
            }.joined()
            return "<page width=\"595\" height=\"842\">\(background)<layer>\(texts)</layer></page>"
        }.joined()
        let xml = "<?xml version=\"1.0\" standalone=\"no\"?><xournal creator=\"test\" fileversion=\"4\"><title>t</title>\(body)</xournal>"
        return try readXopp(Data(xml.utf8)).pages
    }
}
