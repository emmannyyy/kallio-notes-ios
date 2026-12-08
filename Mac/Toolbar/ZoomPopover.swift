import SwiftUI

/// The zoom popover (UI_SPEC §5): out, in, fit width (fit to content on a whiteboard) and 100 %.
struct ZoomPopover: View {
    var viewport: ViewportState
    var send: (Selector) -> Void
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopoverRow(title: "−") { act(#selector(CanvasViewController.zoomOut(_:))) }
            PopoverRow(title: "+") { act(#selector(CanvasViewController.zoomIn(_:))) }
            Divider()
            PopoverRow(title: viewport.isWhiteboard ? "Fit to content" : "Fit width") {
                act(#selector(CanvasViewController.zoomFitWidth(_:)))
            }
            PopoverRow(title: "100%") { act(#selector(CanvasViewController.zoomActualSize(_:))) }
        }
        .padding(10)
        .frame(width: 170)
    }

    private func act(_ selector: Selector) {
        send(selector)
        close()
    }
}
