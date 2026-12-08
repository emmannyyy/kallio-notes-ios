import CoreGraphics
import XoppRender

/// Which tiles one page needs for a viewport. Pure geometry, shared by the iPad and Mac canvases.
public enum TilePlanner {
    /// Tiles for one page. `visible` is the viewport in page-local points, not clipped to the page
    /// (a null or empty rect means there is no viewport). The wanted set is `visible` grown by one
    /// tile side and clipped to the page, so a page just outside the viewport is already sharp when
    /// it scrolls in. A tile is `inMargin` when it is not in the strict visible set.
    public static func specs(
        pageWidth: Double,
        pageHeight: Double,
        visible: CGRect,
        scale: Double
    ) -> [TileLayerController.Spec] {
        guard scale > 0, pageWidth > 0, pageHeight > 0 else { return [] }
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { return [] }
        let page = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        let tileSide = CGFloat(TileGrid.pageSize(scale: scale))
        let wanted = visible.insetBy(dx: -tileSide, dy: -tileSide).intersection(page)
        guard !wanted.isNull, wanted.width > 0, wanted.height > 0 else { return [] }
        let strictLocal = visible.intersection(page)
        let strict: [TileIndex]
        if strictLocal.isNull || strictLocal.width <= 0 || strictLocal.height <= 0 {
            strict = []
        } else {
            strict = TileGrid.tiles(
                intersecting: strictLocal,
                scale: scale,
                margin: 0,
                pageWidth: pageWidth,
                pageHeight: pageHeight
            )
        }
        let withMargin = TileGrid.tiles(
            intersecting: wanted,
            scale: scale,
            margin: 0,
            pageWidth: pageWidth,
            pageHeight: pageHeight
        )
        let strictSet = Set(strict)
        return withMargin.compactMap { index in
            guard let region = TileGrid.clippedPageRect(
                column: index.column,
                row: index.row,
                scale: scale,
                pageWidth: pageWidth,
                pageHeight: pageHeight
            ) else { return nil }
            return TileLayerController.Spec(
                index: index,
                region: region,
                pixelWidth: tilePixels(region.width, scale: scale),
                pixelHeight: tilePixels(region.height, scale: scale),
                scale: scale,
                inMargin: !strictSet.contains(index)
            )
        }
    }

    /// Edge tiles round up so the bitmap covers the fractional last pixel.
    public static func tilePixels(_ points: CGFloat, scale: Double) -> Int {
        let pixels = Int(ceil(Double(points) * scale - 1e-6))
        return min(TileGrid.pixelSize, max(1, pixels))
    }
}
