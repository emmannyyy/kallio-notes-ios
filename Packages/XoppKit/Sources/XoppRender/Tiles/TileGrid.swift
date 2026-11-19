import CoreGraphics

/// 512 × 512 device-pixel tiles. Pure geometry: which tiles a page rect touches, and the page rect of a tile.
public struct TileIndex: Hashable, Sendable {
    public var column: Int
    public var row: Int

    public init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }
}

public enum TileGrid {
    public static let pixelSize = 512

    /// Page points on one side of a tile when `scale` is pixels per point.
    public static func pageSize(scale: Double) -> Double {
        Double(pixelSize) / scale
    }

    public static func pageRect(column: Int, row: Int, scale: Double) -> CGRect {
        let side = pageSize(scale: scale)
        return CGRect(x: Double(column) * side, y: Double(row) * side, width: side, height: side)
    }

    /// Tiles whose page rects meet `rect`, grown by `margin` tiles. Negative tiles are dropped.
    public static func tiles(intersecting rect: CGRect, scale: Double, margin: Int = 0) -> [TileIndex] {
        guard scale > 0, rect.width > 0, rect.height > 0, rect.maxX > 0, rect.maxY > 0 else { return [] }
        let side = pageSize(scale: scale)
        let column0 = max(0, Int(floor(rect.minX / side)) - margin)
        let row0 = max(0, Int(floor(rect.minY / side)) - margin)
        let column1 = Int(floor((rect.maxX - 1e-9) / side)) + margin
        let row1 = Int(floor((rect.maxY - 1e-9) / side)) + margin
        guard column1 >= column0, row1 >= row0 else { return [] }
        var tiles: [TileIndex] = []
        tiles.reserveCapacity((column1 - column0 + 1) * (row1 - row0 + 1))
        for row in row0...row1 {
            for column in column0...column1 {
                tiles.append(TileIndex(column: column, row: row))
            }
        }
        return tiles
    }

    /// `tiles(intersecting:scale:margin:)` does not know the page, so a margin can name a column
    /// past the edge. This drops those, and `clippedPageRect` shortens the last column and row.
    public static func tiles(
        intersecting rect: CGRect,
        scale: Double,
        margin: Int = 0,
        pageWidth: Double,
        pageHeight: Double
    ) -> [TileIndex] {
        guard pageWidth > 0, pageHeight > 0, scale > 0 else { return [] }
        let side = pageSize(scale: scale)
        guard side > 0 else { return [] }
        let columns = max(0, Int(ceil(pageWidth / side - 1e-9)))
        let rows = max(0, Int(ceil(pageHeight / side - 1e-9)))
        guard columns > 0, rows > 0 else { return [] }
        return tiles(intersecting: rect, scale: scale, margin: margin).filter {
            $0.column < columns && $0.row < rows
        }
    }

    /// The page rect of a tile, cut off at the page edge. Nil when the tile starts outside the page.
    public static func clippedPageRect(
        column: Int,
        row: Int,
        scale: Double,
        pageWidth: Double,
        pageHeight: Double
    ) -> CGRect? {
        guard scale > 0, pageWidth > 0, pageHeight > 0, column >= 0, row >= 0 else { return nil }
        var rect = pageRect(column: column, row: row, scale: scale)
        if rect.minX >= pageWidth - 1e-9 || rect.minY >= pageHeight - 1e-9 { return nil }
        let maxX = min(rect.maxX, pageWidth)
        let maxY = min(rect.maxY, pageHeight)
        rect.size.width = maxX - rect.minX
        rect.size.height = maxY - rect.minY
        guard rect.width > 1e-6, rect.height > 1e-6 else { return nil }
        return rect
    }
}
