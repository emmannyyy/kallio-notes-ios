import Foundation

/// Queue order for the one page rasteriser. Higher runs first.
/// Visible tiles beat the margin, the margin beats page previews, and sidebar
/// thumbnails wait behind every preview.
public enum RasterPriority {
    public static let visibleTile = 40
    public static let marginTile = 30
    public static let preview = 20
    public static let nearbyPreview = 10
    public static let sidebarThumbnail = 1
}
