import Observation

/// Where the canvas is looking, for the toolbar (card 005). The canvas writes it, views read it.
@Observable final class ViewportState {
    /// 0-based, the page nearest the viewport centre.
    var currentPage = 0
    var pageCount = 0
    /// `Int((magnification * 100).rounded())`
    var zoomPercent = 100
    var isWhiteboard = false
}
