import CoreGraphics
import Foundation
import XoppCore
import XoppRender

/// A small multi-page PDF for the 200-page jump test. Each page is one short rule,
/// so the file stays well under a megabyte.
enum BlankPdf {
    static func write(pageCount: Int, to url: URL) throws {
        let count = max(1, pageCount)
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw PdfOpenError.unreadable
        }
        for _ in 0..<count {
            context.beginPDFPage(nil)
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(CGRect(x: 36, y: 36, width: 48, height: 2))
            context.endPDFPage()
        }
        context.closePDF()
        try data.write(to: url, options: .atomic)
    }
}
