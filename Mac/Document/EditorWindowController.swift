import AppKit

/// One editor window: a tab of the notebook window group, with a collapsible notes
/// sidebar (empty until card 006) and the editor.
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    static let tabbingIdentifier = "KallioNotebook"
    static let initialSize = NSSize(width: 1200, height: 800)
    static let minimumSize = NSSize(width: 800, height: 560)
    static let frameAutosaveName = "KallioEditor"

    let splitViewController: NSSplitViewController
    let notesItem: NSSplitViewItem
    let editorViewController: EditorViewController

    init() {
        splitViewController = NSSplitViewController()

        let notesViewController = NSViewController()
        notesViewController.view = NSView()
        notesItem = NSSplitViewItem(sidebarWithViewController: notesViewController)
        notesItem.minimumThickness = 220
        notesItem.maximumThickness = 320
        notesItem.isCollapsed = true

        editorViewController = EditorViewController()
        let editorItem = NSSplitViewItem(viewController: editorViewController)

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

    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        DocumentTitle.windowTitle(displayName)
    }

    override func newWindowForTab(_ sender: Any?) {
        NSDocumentController.shared.newDocument(sender)
    }
}
