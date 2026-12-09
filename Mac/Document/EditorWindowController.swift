import AppKit

/// One editor window: a tab of the notebook window group, with the Notes panel on the
/// left and the editor.
final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    static let tabbingIdentifier = "KallioNotebook"
    static let initialSize = NSSize(width: 1200, height: 800)
    static let minimumSize = NSSize(width: 800, height: 560)
    static let frameAutosaveName = "KallioEditor"
    static let notesVisibleKey = "kallio.mac.notesVisible"

    let splitViewController: NSSplitViewController
    let notesItem: NSSplitViewItem
    let editorViewController: EditorViewController

    init() {
        splitViewController = NSSplitViewController()

        let notesViewController = NotesPanelViewController()
        notesItem = NSSplitViewItem(sidebarWithViewController: notesViewController)
        notesItem.minimumThickness = 220
        notesItem.maximumThickness = 320
        // New windows use the state the user left the panel in.
        notesItem.isCollapsed = !(UserDefaults.standard.object(forKey: Self.notesVisibleKey) as? Bool ?? true)

        editorViewController = EditorViewController()
        let editorItem = NSSplitViewItem(viewController: editorViewController)
        // The bar never gets narrower than its 560 pt layout (UI_SPEC §5).
        editorItem.minimumThickness = 560

        splitViewController.addSplitViewItem(notesItem)
        splitViewController.addSplitViewItem(editorItem)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = splitViewController
        // A zero-size content view shrinks the window, so size it after the content view.
        window.setContentSize(Self.initialSize)
        window.contentMinSize = Self.minimumSize
        window.setFrameAutosaveName(Self.frameAutosaveName)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = Self.tabbingIdentifier

        super.init(window: window)
        window.delegate = self
        editorViewController.loadViewIfNeeded()
        window.initialFirstResponder = editorViewController.canvasViewController.documentView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Passes the notebook down to the editor.
    override var document: AnyObject? {
        didSet {
            editorViewController.notebook = document as? NotebookDocument
        }
    }

    /// Zoom and page items work wherever the focus is, a sidebar included.
    private static let canvasActions: Set<Selector> = [
        #selector(CanvasViewController.zoomIn(_:)),
        #selector(CanvasViewController.zoomOut(_:)),
        #selector(CanvasViewController.zoomActualSize(_:)),
        #selector(CanvasViewController.zoomFitWidth(_:)),
        #selector(CanvasViewController.nextPage(_:)),
        #selector(CanvasViewController.previousPage(_:)),
        #selector(CanvasViewController.firstPage(_:)),
        #selector(CanvasViewController.lastPage(_:)),
        #selector(CanvasViewController.goToPage(_:)),
    ]

    /// The tool and toolbar items of the editor itself (UI_SPEC §5): reachable from a sidebar too.
    private static let editorActions: Set<Selector> = [
        #selector(KallioActions.toggleEditorBar(_:)),
        #selector(KallioActions.selectPenTool(_:)),
        #selector(KallioActions.selectHighlighterTool(_:)),
        #selector(KallioActions.selectEraserTool(_:)),
        #selector(KallioActions.selectShapesTool(_:)),
        #selector(KallioActions.selectTextTool(_:)),
        #selector(KallioActions.selectSelectTool(_:)),
        #selector(KallioActions.selectLaserTool(_:)),
        #selector(KallioActions.selectRulerTool(_:)),
        #selector(KallioActions.insertLatex(_:)),
        #selector(KallioActions.insertImage(_:)),
        #selector(KallioActions.togglePagesSidebar(_:)),
        #selector(KallioActions.insertPageAfter(_:)),
        #selector(KallioActions.duplicatePage(_:)),
        #selector(KallioActions.deletePage(_:)),
        #selector(KallioActions.choosePaperStyle(_:)),
        #selector(KallioActions.showLayers(_:)),
        #selector(KallioActions.toggleBookmark(_:)),
        #selector(KallioActions.showContents(_:)),
    ]

    /// Cut, copy, paste, delete and select all operate on the canvas selection (card 012).
    private static let clipboardActions: Set<Selector> = [
        #selector(CanvasDocumentView.cut(_:)),
        #selector(CanvasDocumentView.copy(_:)),
        #selector(CanvasDocumentView.paste(_:)),
        #selector(CanvasDocumentView.delete(_:)),
        #selector(CanvasDocumentView.selectAll(_:)),
    ]

    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if Self.canvasActions.contains(action) {
            return editorViewController.canvasViewController
        }
        // The editor bar's own actions, so they still work when the focus is in a sidebar
        // or the bar is hidden.
        if Self.editorActions.contains(action) {
            return editorViewController
        }
        // Undo and redo from a sidebar too; a text field being edited keeps its own.
        if action == #selector(CanvasDocumentView.undo(_:)) || action == #selector(CanvasDocumentView.redo(_:)),
           !(window?.firstResponder is NSText) {
            return editorViewController.canvasViewController.documentView
        }
        // The Edit menu's clipboard commands belong to the canvas selection, unless a text field
        // is being edited (it keeps its own cut/copy/paste).
        if Self.clipboardActions.contains(action), !(window?.firstResponder is NSText) {
            return editorViewController.canvasViewController.documentView
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        DocumentTitle.windowTitle(displayName)
    }

    override func newWindowForTab(_ sender: Any?) {
        NSDocumentController.shared.newDocument(sender)
    }

    // MARK: - View → Show Notes

    @objc func toggleNotesPanel(_ sender: Any?) {
        let collapse = !notesItem.isCollapsed
        UserDefaults.standard.set(!collapse, forKey: Self.notesVisibleKey)
        notesItem.animator().isCollapsed = collapse
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(KallioActions.toggleNotesPanel(_:)) {
            menuItem.title = notesItem.isCollapsed ? "Show Notes" : "Hide Notes"
        }
        return true
    }
}
