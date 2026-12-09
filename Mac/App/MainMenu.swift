import AppKit

/// The whole menu bar, built in code. No storyboard, no xib.
///
/// Items whose action no responder implements yet are greyed out by AppKit; that is
/// expected until the later cards put the actions on the responder chain.
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu(title: "Kallio Notes")
        let services = NSMenu(title: "Services")
        NSApp.servicesMenu = services
        appMenu.addItem(item("About Kallio Notes", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings…", #selector(KallioActions.showSettings(_:)), key: ",", [.command]))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Services", nil, submenu: services))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Hide Kallio Notes", #selector(NSApplication.hide(_:)), key: "h", [.command]))
        appMenu.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), key: "h", [.command, .option]))
        appMenu.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Quit Kallio Notes", #selector(NSApplication.terminate(_:)), key: "q", [.command]))
        main.addItem(top("Kallio Notes", appMenu))

        let fileMenu = NSMenu(title: "File")
        let openRecent = NSMenu(title: "Open Recent")
        openRecent.addItem(item("Clear Menu", #selector(NSDocumentController.clearRecentDocuments(_:))))
        fileMenu.addItem(item("New", #selector(NSDocumentController.newDocument(_:)), key: "n", [.command]))
        fileMenu.addItem(item("New Whiteboard", #selector(KallioActions.newWhiteboard(_:)), key: "n", [.command, .shift]))
        fileMenu.addItem(item("Open…", #selector(NSDocumentController.openDocument(_:)), key: "o", [.command]))
        fileMenu.addItem(item("Open Recent", nil, submenu: openRecent))
        fileMenu.addItem(.separator())
        fileMenu.addItem(item("Import PDF…", #selector(KallioActions.importPDF(_:))))
        fileMenu.addItem(item("Import from Xournal++…", #selector(KallioActions.importXournal(_:))))
        fileMenu.addItem(.separator())
        fileMenu.addItem(item("Close", #selector(NSWindow.performClose(_:)), key: "w", [.command]))
        // These three AppKit selectors are renamed in Swift, so they are spelled out.
        fileMenu.addItem(item("Save", NSSelectorFromString("saveDocument:"), key: "s", [.command]))
        fileMenu.addItem(item("Save As…", NSSelectorFromString("saveDocumentAs:"), key: "s", [.command, .shift]))
        fileMenu.addItem(item("Revert to Saved", NSSelectorFromString("revertDocumentToSaved:")))
        fileMenu.addItem(.separator())
        fileMenu.addItem(item("Export as PDF…", #selector(KallioActions.exportPDF(_:)), key: "e", [.command, .shift]))
        fileMenu.addItem(item("Print…", #selector(NSDocument.printDocument(_:)), key: "p", [.command]))
        main.addItem(top("File", fileMenu))

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(item("Undo", Selector(("undo:")), key: "z", [.command]))
        editMenu.addItem(item("Redo", Selector(("redo:")), key: "z", [.command, .shift]))
        editMenu.addItem(.separator())
        editMenu.addItem(item("Cut", #selector(NSText.cut(_:)), key: "x", [.command]))
        editMenu.addItem(item("Copy", #selector(NSText.copy(_:)), key: "c", [.command]))
        editMenu.addItem(item("Paste", #selector(NSText.paste(_:)), key: "v", [.command]))
        editMenu.addItem(item("Delete", #selector(NSText.delete(_:))))
        editMenu.addItem(item("Select All", #selector(NSText.selectAll(_:)), key: "a", [.command]))
        editMenu.addItem(.separator())
        editMenu.addItem(item("Find…", #selector(KallioActions.showFind(_:)), key: "f", [.command]))
        editMenu.addItem(item("Find Next", #selector(KallioActions.findNext(_:)), key: "g", [.command]))
        editMenu.addItem(item("Find Previous", #selector(KallioActions.findPrevious(_:)), key: "g", [.command, .shift]))
        main.addItem(top("Edit", editMenu))

        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(item("Zoom In", #selector(KallioActions.zoomIn(_:)), key: "+", [.command]))
        // A keyboard layout that needs ⇧ for "+" still types ⌘=, so a hidden twin answers it.
        let zoomInAlternate = item("Zoom In", #selector(KallioActions.zoomIn(_:)), key: "=", [.command])
        zoomInAlternate.isAlternate = false
        zoomInAlternate.isHidden = true
        zoomInAlternate.allowsKeyEquivalentWhenHidden = true
        viewMenu.addItem(zoomInAlternate)
        viewMenu.addItem(item("Zoom Out", #selector(KallioActions.zoomOut(_:)), key: "-", [.command]))
        viewMenu.addItem(item("Actual Size", #selector(KallioActions.zoomActualSize(_:)), key: "0", [.command]))
        viewMenu.addItem(item("Fit Width", #selector(KallioActions.zoomFitWidth(_:))))
        viewMenu.addItem(.separator())
        viewMenu.addItem(item("Show Notes", #selector(KallioActions.toggleNotesPanel(_:)), key: "1", [.command, .option]))
        viewMenu.addItem(item("Show Pages", #selector(KallioActions.togglePagesSidebar(_:)), key: "2", [.command, .option]))
        viewMenu.addItem(item("Hide Toolbar", #selector(KallioActions.toggleEditorBar(_:)), key: "t", [.command, .option]))
        viewMenu.addItem(.separator())
        viewMenu.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), key: "f", [.command, .control]))
        main.addItem(top("View", viewMenu))

        let navigationMenu = NSMenu(title: "Navigation")
        navigationMenu.addItem(item("Next Page", #selector(KallioActions.nextPage(_:)), key: arrow(NSDownArrowFunctionKey), [.command]))
        navigationMenu.addItem(item("Previous Page", #selector(KallioActions.previousPage(_:)), key: arrow(NSUpArrowFunctionKey), [.command]))
        navigationMenu.addItem(item("First Page", #selector(KallioActions.firstPage(_:))))
        navigationMenu.addItem(item("Last Page", #selector(KallioActions.lastPage(_:))))
        navigationMenu.addItem(item("Go to Page…", #selector(KallioActions.goToPage(_:)), key: "g", [.command, .option]))
        navigationMenu.addItem(.separator())
        navigationMenu.addItem(item("Bookmark This Page", #selector(KallioActions.toggleBookmark(_:)), key: "d", [.command]))
        navigationMenu.addItem(item("Contents", #selector(KallioActions.showContents(_:))))
        main.addItem(top("Navigation", navigationMenu))

        let journalMenu = NSMenu(title: "Journal")
        journalMenu.addItem(item("Insert Page After", #selector(KallioActions.insertPageAfter(_:))))
        journalMenu.addItem(item("Duplicate Page", #selector(KallioActions.duplicatePage(_:))))
        journalMenu.addItem(item("Delete Page", #selector(KallioActions.deletePage(_:))))
        journalMenu.addItem(.separator())
        journalMenu.addItem(item("Insert Image…", #selector(KallioActions.insertImage(_:))))
        journalMenu.addItem(item("Paper Style…", #selector(KallioActions.choosePaperStyle(_:))))
        journalMenu.addItem(item("Layers…", #selector(KallioActions.showLayers(_:))))
        main.addItem(top("Journal", journalMenu))

        let toolsMenu = NSMenu(title: "Tools")
        toolsMenu.addItem(item("Pen", #selector(KallioActions.selectPenTool(_:))))
        toolsMenu.addItem(item("Highlighter", #selector(KallioActions.selectHighlighterTool(_:))))
        toolsMenu.addItem(item("Eraser", #selector(KallioActions.selectEraserTool(_:))))
        toolsMenu.addItem(item("Shapes", #selector(KallioActions.selectShapesTool(_:))))
        toolsMenu.addItem(item("Text", #selector(KallioActions.selectTextTool(_:))))
        toolsMenu.addItem(item("Select", #selector(KallioActions.selectSelectTool(_:))))
        toolsMenu.addItem(.separator())
        toolsMenu.addItem(item("Laser Pointer", #selector(KallioActions.selectLaserTool(_:))))
        toolsMenu.addItem(item("Ruler", #selector(KallioActions.selectRulerTool(_:))))
        toolsMenu.addItem(item("LaTeX…", #selector(KallioActions.insertLatex(_:))))
        main.addItem(top("Tools", toolsMenu))

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m", [.command]))
        windowMenu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        windowMenu.addItem(.separator())
        windowMenu.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        NSApp.windowsMenu = windowMenu
        main.addItem(top("Window", windowMenu))

        let helpMenu = NSMenu(title: "Help")
        NSApp.helpMenu = helpMenu
        main.addItem(top("Help", helpMenu))

        return main
    }

    /// One top-level item. The title goes on both the item and its submenu.
    private static func top(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menu.title = title
        item.submenu = menu
        return item
    }

    /// One command. Key equivalents are always a lower-case letter (or the key glyph);
    /// ⇧ lives in the mask, never in the key.
    private static func item(
        _ title: String,
        _ action: Selector?,
        key: String = "",
        _ modifiers: NSEvent.ModifierFlags = []
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private static func item(_ title: String, _ action: Selector?, submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    private static func arrow(_ key: Int) -> String {
        String(UnicodeScalar(key)!)
    }
}
