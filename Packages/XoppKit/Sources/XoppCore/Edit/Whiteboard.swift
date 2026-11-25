import Foundation

/// Infinite whiteboard (xournal-ios#14, spec xournal-web#30). A port of xournal-web
/// `src/format/whiteboard.ts` and `src/edit/whiteboard.ts`; see docs/WHITEBOARD.md.
///
/// A whiteboard is an ordinary .xopp with one page that has a solid background and a layer
/// named `Whiteboard`. Xournal++ keeps layer names when it saves, so the mark survives a round
/// trip through the desktop app, which shows the file as one big page.
///
/// - While open, the page grows right and down so there is always more board past the view
///   (`roomFor`). Growth changes only the open model: no edit, no unsaved mark, nothing shifted.
/// - When saved, the page is written at the size of what is drawn on it plus `pad`
///   (`savedSize`), never smaller than a new board.
public enum Whiteboard {
    /// The layer name that marks a whiteboard.
    public static let layerName = "Whiteboard"
    /// Size of a new whiteboard page, in points (also the smallest size it is ever saved at).
    public static let startWidth: Double = 1600
    public static let startHeight: Double = 1200
    /// Saved margin past the right-most and bottom-most ink, in points.
    public static let pad: Double = 120
    /// Growth steps are rounded up to this many points, so a slow pan grows the page rarely.
    public static let chunk: Double = 400
    /// Room kept past the view, in viewports: grow when less than `low` is left, up to `high`.
    public static let low: Double = 0.5
    public static let high: Double = 1.5
    /// A whiteboard zooms out further than a page document (which stops at 20 %).
    public static let minZoom: Double = 0.1
    /// Fit to content never zooms in past this.
    public static let fitMaxZoom: Double = 2
    /// Screen points left around the content by Fit to content.
    public static let fitMargin: Double = 24

    /// True for a whiteboard: exactly one page, with a solid background and a layer named `Whiteboard`.
    public static func isWhiteboard(_ pages: [Page]) -> Bool {
        guard pages.count == 1, let page = pages.first else { return false }
        guard case .solid = page.background else { return false }
        return page.layers.contains { $0.name == layerName }
    }

    /// The area an element can paint, in page points. Strokes are padded by the widest a
    /// pressure stroke can be drawn (`fountainMax`) plus a point of antialiasing; text gets a
    /// little slack for italic overhang and descenders.
    public static func paintBox(
        _ element: Element,
        measure: TextMeasure,
        imageSize: ImageMeasure? = nil
    ) -> Box? {
        switch element {
        case .stroke(let stroke):
            guard let b = stroke.bounds else { return nil }
            let r = max(stroke.width, b.maxWidth) * fountainMax / 2 + 1
            return Box(minX: b.minX - r, minY: b.minY - r, maxX: b.maxX + r, maxY: b.maxY + r)
        case .text(let box):
            guard let b = textBox(box, measure: measure) else { return nil }
            return expandBox(b, 4)
        case .image(let box):
            return imageBox(box, imageSize: imageSize)
        case .unknown:
            return nil
        }
    }

    /// Everything drawn on the page (every layer, shown or not), or nil when it is empty.
    public static func contentBounds(
        _ page: Page,
        measure: TextMeasure,
        imageSize: ImageMeasure? = nil
    ) -> Box? {
        var out: Box?
        for layer in page.layers {
            for element in layer.elements {
                guard let b = paintBox(element, measure: measure, imageSize: imageSize) else { continue }
                guard b.minX.isFinite, b.minY.isFinite, b.maxX.isFinite, b.maxY.isFinite else { continue }
                if var o = out {
                    o.minX = min(o.minX, b.minX)
                    o.minY = min(o.minY, b.minY)
                    o.maxX = max(o.maxX, b.maxX)
                    o.maxY = max(o.maxY, b.maxY)
                    out = o
                } else {
                    out = b
                }
            }
        }
        return out
    }

    /// The page size to write to the file: the content's right and bottom edges plus `pad`,
    /// at least the start size, in whole points.
    public static func savedSize(_ page: Page, measure: TextMeasure) -> (width: Double, height: Double) {
        savedSize(content: contentBounds(page, measure: measure))
    }

    public static func savedSize(content b: Box?) -> (width: Double, height: Double) {
        let width = max(startWidth, b.map { ceil($0.maxX + pad) } ?? 0)
        let height = max(startHeight, b.map { ceil($0.maxY + pad) } ?? 0)
        return (width, height)
    }

    /// The size the open page should grow to so that `view` (page points) has at least `low`
    /// of a viewport of board past its right and bottom edges, or nil when it already has.
    /// Growth goes to `high` viewports past the view, rounded up to `chunk`; never shrinks.
    public static func roomFor(
        pageWidth: Double,
        pageHeight: Double,
        view: Box
    ) -> (width: Double, height: Double)? {
        let viewW = view.maxX - view.minX
        let viewH = view.maxY - view.minY
        guard viewW > 0, viewH > 0, viewW.isFinite, viewH.isFinite else { return nil }
        var width = pageWidth
        var height = pageHeight
        if view.maxX + viewW * low > width {
            width = max(width, roundUp(view.maxX + viewW * high, chunk))
        }
        if view.maxY + viewH * low > height {
            height = max(height, roundUp(view.maxY + viewH * high, chunk))
        }
        return width == pageWidth && height == pageHeight ? nil : (width, height)
    }

    /// Before a save: write the whiteboard's content size into the page's XML (`width`,
    /// `height`). The open page keeps its larger size in the model. Does nothing to other
    /// documents. Returns true when the page node changed.
    @discardableResult
    public static func prepareForSave(_ document: XoppDocument, measure: TextMeasure) -> Bool {
        guard document.isWhiteboard, let page = document.pages.first else { return false }
        return page.writeSavedSize(savedSize(page, measure: measure))
    }

    /// The page as exported to PDF and drawn on the library cover: a whiteboard becomes one
    /// page the size it is saved at (a shallow copy sharing the layers; the open page is
    /// untouched). Other documents' pages are returned as they are. Port of `boardForExport`.
    public static func pagesForExport(_ document: XoppDocument, measure: TextMeasure) -> [Page] {
        guard document.isWhiteboard, let page = document.pages.first else { return document.pages }
        let size = savedSize(page, measure: measure)
        return [Page(
            width: size.width,
            height: size.height,
            background: page.background,
            layers: page.layers,
            node: page.node,
            activeLayer: page.activeLayer,
            revision: page.revision
        )]
    }

    /// Zoom and page-point centre that show all the content (or the start area of an empty
    /// board) in a `viewWidth` × `viewHeight` viewport.
    public static func fitContent(
        _ page: Page,
        measure: TextMeasure,
        viewWidth: Double,
        viewHeight: Double,
        maxZoom: Double = fitMaxZoom
    ) -> (zoom: Double, centerX: Double, centerY: Double) {
        fitContent(
            content: contentBounds(page, measure: measure),
            pageWidth: page.width,
            pageHeight: page.height,
            viewWidth: viewWidth,
            viewHeight: viewHeight,
            maxZoom: maxZoom
        )
    }

    public static func fitContent(
        content: Box?,
        pageWidth: Double,
        pageHeight: Double,
        viewWidth: Double,
        viewHeight: Double,
        maxZoom: Double = fitMaxZoom
    ) -> (zoom: Double, centerX: Double, centerY: Double) {
        let b = content ?? Box(
            minX: 0,
            minY: 0,
            maxX: min(pageWidth, startWidth),
            maxY: min(pageHeight, startHeight)
        )
        let w = max(1, b.maxX - b.minX)
        let h = max(1, b.maxY - b.minY)
        let zoom = max(minZoom, min(maxZoom, (viewWidth - fitMargin * 2) / w, (viewHeight - fitMargin * 2) / h))
        return (zoom, (b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2)
    }

    private static func roundUp(_ n: Double, _ step: Double) -> Double {
        ceil(n / step) * step
    }
}

extension XoppDocument {
    /// See `Whiteboard.isWhiteboard`. Computed, so renaming the layer or adding a page turns
    /// it back into an ordinary notebook, as on the web.
    public var isWhiteboard: Bool { Whiteboard.isWhiteboard(pages) }
}

/// A rough text box for code that has no CoreText (XoppCore). The app swaps in the real
/// measure (`XoppWriter.boardTextMeasure = measureTextBox`).
public func estimateTextBox(_ box: TextBox) -> TextSize {
    let lines = box.text.split(separator: "\n", omittingEmptySubsequences: false)
    let longest = lines.map(\.count).max() ?? 0
    return TextSize(width: Double(longest) * box.size * 0.6, height: Double(max(1, lines.count)) * box.size * 1.2)
}
