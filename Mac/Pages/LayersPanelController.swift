import AppKit
import XoppCore

/// Hosts the Layers panel in an `NSPopover` (or a sheet when the toolbar is hidden), and keeps it
/// showing the page the canvas is on. Every command goes back to `EditorViewController`, so the
/// model edits stay one undo step each and the tiles repaint.
final class LayersPanelController: NSViewController {
    let panel = LayersPanelView()
    var onClose: (() -> Void)? {
        didSet { panel.onClose = onClose }
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = NSSize(width: 380, height: 280)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        panel.frame = NSRect(origin: .zero, size: preferredContentSize)
        panel.autoresizingMask = [.width, .height]
        view = panel
    }

    /// Shows `page` (and only that page) in the panel, dimmed when it takes no layer edits.
    func reload(page: Page, index: Int, editable: Bool) {
        loadViewIfNeeded()
        panel.show(page: page, index: index, editable: editable)
    }

    override func cancelOperation(_ sender: Any?) {
        onClose?()
    }
}
