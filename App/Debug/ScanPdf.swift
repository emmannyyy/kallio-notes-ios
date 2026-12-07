#if DEBUG || XW_TEST_HOOKS
import UIKit
import XoppCore

/// UI tests and screenshots (`-xwPdfScan <pages>`): an A4 PDF like a scan. The pages are pictures
/// of the `-xwPdfText` lines with no text layer, so only reading them can find a word. With
/// `textPages` those pages keep real text, for a PDF that is partly scanned.
enum ScanPdf {
    static func write(pageCount: Int, textPages: Set<Int> = [], to url: URL) throws {
        let bounds = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 18),
            .foregroundColor: UIColor.black,
        ]
        func draw(_ page: Int) {
            for (row, line) in TextPdf.lines(page: page).enumerated() {
                (line as NSString).draw(at: CGPoint(x: 72, y: 96 + CGFloat(row) * 48), withAttributes: attributes)
            }
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for page in 0..<max(1, pageCount) {
                context.beginPage()
                if textPages.contains(page) {
                    draw(page)
                    continue
                }
                autoreleasepool {
                    let picture = UIGraphicsImageRenderer(size: bounds.size, format: format).image { image in
                        UIColor.white.setFill()
                        image.fill(bounds)
                        draw(page)
                    }
                    picture.draw(in: bounds)
                }
            }
        }
    }
}
#endif
