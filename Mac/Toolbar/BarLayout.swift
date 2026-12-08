import CoreGraphics

/// Which optional items of the editor bar a given width has room for (UI_SPEC §5).
/// Pure, so the four breakpoints can be tested without a window.
struct BarLayout: Equatable {
    /// The inline 3 colours | 3 sizes favourites strip.
    var showFavourites: Bool
    var showFind: Bool
    var showShare: Bool
    var showPageChip: Bool

    static func fit(width: CGFloat) -> BarLayout {
        BarLayout(
            showFavourites: width >= 1024,
            showFind: width >= 720,
            showShare: width >= 680,
            showPageChip: width >= 620
        )
    }
}
