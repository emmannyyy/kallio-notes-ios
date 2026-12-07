import CoreGraphics
import Foundation
import XoppCore

/// Flattens a document to PDF. Each page draws the source PDF as vectors, or the paper,
/// then the visible layers through the same painters the screen uses. The painters
/// are y-down, so the PDF context is flipped once per page. Text stays real text
/// (`CTLineDraw`). Highlighter ink is multiply, from `StrokePainter`.
public enum PdfExporter {
    public static func makePDF(
        document: XoppDocument,
        pdf: PdfDocumentHandle?,
        cache: ImageCache,
        assets: PdfAssetBag,
        onPage: ((Int, Int) -> Void)? = nil,
        onFinish: (() -> Void)? = nil
    ) -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return Data() }
        // A whiteboard is one big page at its saved (content) size (xournal-web#30).
        let source = Whiteboard.pagesForExport(document, measure: measureTextBox)
        let first = source.first
        var media = CGRect(
            x: 0,
            y: 0,
            width: first?.width ?? 595.28,
            height: first?.height ?? 841.89
        )
        guard let context = CGContext(consumer: consumer, mediaBox: &media, nil) else { return Data() }
        let pages = source.isEmpty ? [blankPage()] : source
        let total = pages.count
        for (index, page) in pages.enumerated() {
            onPage?(index + 1, total)
            autoreleasepool {
                var box = CGRect(x: 0, y: 0, width: page.width, height: page.height)
                let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
                context.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
                context.saveGState()
                context.translateBy(x: 0, y: box.height)
                context.scaleBy(x: 1, y: -1)
                draw(page, pdf: pdf, cache: cache, assets: assets, in: context)
                context.restoreGState()
                context.endPDFPage()
            }
        }
        onFinish?()
        context.closePDF()
        return data as Data
    }

    private static func blankPage() -> Page {
        Page(
            width: 595.28,
            height: 841.89,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [],
            node: XmlElement(name: "page")
        )
    }

    private static func draw(
        _ page: Page,
        pdf: PdfDocumentHandle?,
        cache: ImageCache,
        assets: PdfAssetBag,
        in context: CGContext
    ) {
        let snapshot = PageSnapshot(page: page)
        switch snapshot.background {
        case .solid(let color, let style, let config):
            PaperPainter.draw(
                width: snapshot.width,
                height: snapshot.height,
                color: color,
                style: style,
                config: config,
                in: context
            )
        case .pdf(let index, _, _):
            fillWhite(width: snapshot.width, height: snapshot.height, in: context)
            if let pdf {
                drawSource(pdf, pageIndex: index, width: snapshot.width, height: snapshot.height, in: context)
            }
        case .pixmap(let filename, let domain):
            fillWhite(width: snapshot.width, height: snapshot.height, in: context)
            PixmapBackground.draw(
                filename: filename,
                domain: domain,
                assets: assets,
                cache: cache,
                width: snapshot.width,
                height: snapshot.height,
                in: context
            )
        }
        for layer in snapshot.layers {
            for element in layer {
                switch element {
                case .stroke(let stroke):
                    StrokePainter.draw(stroke, in: context)
                case .text(let box):
                    TextPainter.draw(box, in: context)
                case .image(let box):
                    ImagePainter.draw(box, in: context, cache: cache, vectorFormulas: true)
                case .unknown:
                    break
                }
            }
        }
    }

    /// The source page, stretched into the model page, still as PDF operators.
    private static func drawSource(
        _ handle: PdfDocumentHandle,
        pageIndex: Int,
        width: Double,
        height: Double,
        in context: CGContext
    ) {
        _ = handle.withPage(pageIndex) { page -> Bool in
            context.saveGState()
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            let dest = CGRect(x: 0, y: 0, width: width, height: height)
            context.concatenate(
                page.getDrawingTransform(.cropBox, rect: dest, rotate: 0, preserveAspectRatio: false)
            )
            context.drawPDFPage(page)
            context.restoreGState()
            return true
        }
    }

    private static func fillWhite(width: Double, height: Double, in context: CGContext) {
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
}
