import AppKit
import SwiftUI

/// The File and Share button menus (UI_SPEC §5 and §10). One is built each time its button is
/// clicked, so its titles follow the window's state. Items have no target: they travel up the
/// responder chain, which is also what greys out the ones no responder implements yet.
enum BarMenus {
    static func fileMenu(barHidden: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("New", #selector(NSDocumentController.newDocument(_:))))
        menu.addItem(item("New Whiteboard", #selector(KallioActions.newWhiteboard(_:))))
        menu.addItem(item("Open…", #selector(NSDocumentController.openDocument(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Insert Page After", #selector(KallioActions.insertPageAfter(_:))))
        menu.addItem(item("Duplicate Page", #selector(KallioActions.duplicatePage(_:))))
        menu.addItem(item("Delete Page", #selector(KallioActions.deletePage(_:))))
        menu.addItem(item("Paper Style…", #selector(KallioActions.choosePaperStyle(_:))))
        menu.addItem(item("Layers…", #selector(KallioActions.showLayers(_:))))
        menu.addItem(item("Insert Image…", #selector(KallioActions.insertImage(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Find…", #selector(KallioActions.showFind(_:))))
        menu.addItem(item(barHidden ? "Show Toolbar" : "Hide Toolbar", #selector(KallioActions.toggleEditorBar(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(KallioActions.showSettings(_:))))
        return menu
    }

    static func shareMenu() -> NSMenu {
        let menu = NSMenu()
        for (title, action, tip) in [
            ("Share as PDF", "shareAsPDF:", "Your pages with your writing on them"),
            ("Print", "printDocument:", "Send your pages to a printer"),
            ("Save a copy", "saveDocumentTo:", "Keep a backup of this notebook on your device"),
            ("Export for Xournal++", "exportForXournal:", "The .xopp file"),
        ] {
            let item = item(title, NSSelectorFromString(action))
            item.toolTip = tip
            menu.addItem(item)
        }
        return menu
    }

    private static func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = nil
        return item
    }
}

/// A weak handle on the AppKit view behind a SwiftUI button, so a menu can be popped under it.
final class MenuAnchorBox {
    weak var view: NSView?
}

/// An invisible, click-through view behind the File and Share buttons. Its frame is the
/// button's, which is what the menu pops below.
struct MenuAnchor: NSViewRepresentable {
    let box: MenuAnchorBox

    func makeNSView(context: Context) -> NSView {
        let view = PassThroughView()
        box.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        box.view = nsView
    }
}

/// Flipped, so a menu at `(0, height + 4)` is 4 pt under the button, and invisible to the mouse.
private final class PassThroughView: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
