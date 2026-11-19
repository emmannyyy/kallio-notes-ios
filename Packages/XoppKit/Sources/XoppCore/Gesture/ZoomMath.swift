import Foundation

/// Zoom limits from `ui/zoom.ts`. Zoom 1 means one page point is one screen point.
/// The rest of that file (anchors, the gap-aware content transform) stays with the scroll view:
/// `UIScrollView` scales the whole content view, gaps included.
public enum ZoomMath {
    public static let maxZoom = 8.0
    /// Minimum zoom shows about this many page-widths across the viewport.
    public static let pagesAcross = 3.0
    /// Vertical space between pages, in zoom-1 content points (`Viewer.tsx` `GAP`).
    public static let pageGap = 16.0

    public static func minimumZoom(pageWidth: Double, viewportWidth: Double) -> Double {
        if !(pageWidth > 0) || !(viewportWidth > 0) { return 0.35 }
        let z = viewportWidth / (pagesAcross * pageWidth)
        return min(1, max(0.2, z))
    }

    public static func clampZoom(_ zoom: Double, minimum: Double) -> Double {
        let floor = minimum.isFinite ? minimum : 0.35
        if !zoom.isFinite { return floor }
        return min(maxZoom, max(floor, zoom))
    }

    /// Pages stacked at zoom 1: a gap, each page, a gap, then one more gap.
    /// That is the web layout when zoom is 1. Wider pages are centred in the stack.
    public static func layout(pageSizes: [(width: Double, height: Double)]) -> (pages: [PagePlacement], contentWidth: Double, contentHeight: Double) {
        var maxWidth = 1.0
        for size in pageSizes where size.width > maxWidth { maxWidth = size.width }
        var y = pageGap
        var pages: [PagePlacement] = []
        pages.reserveCapacity(pageSizes.count)
        for size in pageSizes {
            let x = max(0, (maxWidth - size.width) / 2)
            pages.append(PagePlacement(x: x, y: y, width: size.width, height: size.height))
            y += size.height + pageGap
        }
        return (pages, maxWidth, y + pageGap)
    }

    /// Index of the page whose centre is closest to `contentMidY` (zoom-1 content points).
    public static func pageNearestCenter(_ pages: [PagePlacement], contentMidY: Double) -> Int {
        guard !pages.isEmpty else { return 0 }
        var best = 0
        var bestDist = Double.infinity
        for (index, page) in pages.enumerated() {
            let dist = abs(page.y + page.height / 2 - contentMidY)
            if dist < bestDist {
                bestDist = dist
                best = index
            }
        }
        return best
    }
}

public struct PagePlacement: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}
