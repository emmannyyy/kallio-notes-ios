#if DEBUG
import PDFKit
import SwiftUI
import UIKit
import XoppCore
import XoppFind
import XoppKallio
import XoppSync

/// Screenshot harness that needs no XCUITest (`scripts/p7-shots.sh`). DEBUG builds only.
///
/// Launch arguments:
/// - `-xwShow <surface>`: open one UI surface (see `Surface`; `-xwShow list` prints the names).
/// - `-xwTool <name>`: pick a tool first (`CanvasTool` raw values).
/// - `-xwOrient portrait|landscape`: ask for that interface orientation.
/// - `-xwSplitWidth <points>`: lay the app out in a narrow, compact window, as in Split View.
/// - `-xwFakeAccount signed-out|member|denied`: a cloud account look with no network (the account
///   surfaces pick their own). `-xwFakeDeletion staff|offline` picks how a deletion ends.
/// - `-xwDoc blank|pdf|board|textpdf|outline|handwriting|handwriting50|scan|scan30|scan100`: the
///   notebook to open (default `blank`). The Find screens pick their own and check the find state as they go, so
///   don't pass this for them; the bookmark and contents screens use `outline`, a three-page PDF
///   with a table of contents. `find-ink-timing` and `find-scan-timing` also write a `note=FIND-TIMING …` line.
///
/// Use with `-xwUITest -xwResetLibrary -xwLibrary -xwHideDebugChrome`. When the screen is ready the
/// harness writes `Library/Caches/xw-shot-ready.txt`, which the script waits for.
@MainActor
enum ShotHarness {
    static let sheetNotification = Notification.Name("xw-shot-sheet")

    enum Surface: String, CaseIterable {
        case editor
        case pen
        case highlighter
        case eraser
        case shapes
        case text
        case select
        case selection
        case pdfSelect = "pdf-select"
        case colorEditor = "color-editor"
        case sizeEditor = "size-editor"
        case penPalette = "pen-palette"
        case colorPicker = "color-picker"
        case colorPickerInvalid = "color-picker-invalid"
        case pencilColors = "pencil-colors"
        case textColors = "text-colors"
        case selectColors = "select-colors"
        case stabiliserMenu = "stabiliser-menu"
        case more
        case ruler
        case zoom
        case share
        case fileMenu = "file-menu"
        case sidebarPages = "sidebar-pages"
        case sidebarOutline = "sidebar-outline"
        case sidebarBookmarks = "sidebar-bookmarks"
        case sidebarBookmarksEmpty = "sidebar-bookmarks-empty"
        case sidebarContents = "sidebar-contents"
        case ribbons
        case bookmarkToast = "bookmark-toast"
        case layers
        case find
        case findResults = "find-results"
        case findEmpty = "find-empty"
        case findInk = "find-ink"
        case findInkProgress = "find-ink-progress"
        case findInkWaiting = "find-ink-waiting"
        case findInkTiming = "find-ink-timing"
        case findScan = "find-scan"
        case findScanProgress = "find-scan-progress"
        case findScanTiming = "find-scan-timing"
        case findHud = "find-hud"
        case latex
        case settings
        case shortcuts
        case addPage = "add-page"
        case pagePaper = "page-paper"
        case deletePage = "delete-page"
        case tabs
        case blankSheet = "blank-sheet"
        case tips
        case whiteboard
        case library
        case pencilTools = "pencil-tools"
        case pencilInk = "pencil-ink"
        case splineBar = "spline-bar"
        case shareError = "share-error"
        case damagedPage = "damaged-page"
        case missingStrip = "missing-strip"
        case missingDialog = "missing-dialog"
        case sidebarSelect = "sidebar-select"
        case samePdf = "same-pdf"
        case about
        case libraryItems = "library-items"
        case signIn = "sign-in"
        case account
        case accountSignedOut = "account-signed-out"
        case accountDelete = "account-delete"
        case accountDeleteConfirm = "account-delete-confirm"
        case accountDeleted = "account-deleted"
        case accessDenied = "access-denied"

        /// Reached through the Settings sheet.
        var isAccountSettings: Bool {
            [.account, .accountSignedOut, .accountDelete, .accountDeleteConfirm].contains(self)
        }

        /// Shown over the library, with no notebook open.
        var staysOnLibrary: Bool {
            isAccountSettings || [.library, .signIn, .accountDeleted, .accessDenied].contains(self)
        }
    }

    static var requested: Surface? {
        value("-xwShow").flatMap(Surface.init(rawValue:))
    }

    static var fakeAccount: String? {
        if let asked = value("-xwFakeAccount") { return asked }
        guard let surface = requested else { return nil }
        if surface == .signIn || surface == .accountSignedOut { return "signed-out" }
        if surface == .accessDenied { return "denied" }
        return surface.isAccountSettings ? "member" : nil
    }

    private static var backdrop: UIWindow?
    private static var problems: [String] = []
    /// Extra facts for the ready file.
    private static var extras: [String] = []
    private static let stalls = StallMonitor()

    private static func value(_ name: String) -> String? {
        let args = LaunchArgs.current
        guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    static func startIfRequested() {
        let names = ["-xwShow", "-xwOrient", "-xwSplitWidth"]
        guard LaunchArgs.current.contains(where: names.contains) else { return }
        try? FileManager.default.removeItem(at: readyFile)
        if value("-xwShow") == "list" {
            let list = Surface.allCases.map(\.rawValue).joined(separator: " ")
            print("xw-shot surfaces: \(list)")
            write(["status=ok", "surfaces=\(list)"])
            return
        }
        UIView.setAnimationsEnabled(false)
        Task { @MainActor in await run() }
    }

    // MARK: - Run

    private static func run() async {
        guard await wait(for: { window != nil }), let window else { return finish("no window") }
        if let orientation = value("-xwOrient") {
            await rotate(window, to: orientation)
        }
        if let raw = value("-xwSplitWidth"), let width = Double(raw) {
            split(window, width: width)
            await pause(0.5)
        }
        let name = value("-xwShow") ?? "editor"
        guard let surface = Surface(rawValue: name) else { return finish("unknown surface \(name)") }
        if !surface.staysOnLibrary {
            guard await openDocument(for: surface) else { return finish("editor did not open") }
        } else if surface != .library {
            await pause(1.5) // The account's library is switched in after the first frame.
        }
        if let raw = value("-xwTool") {
            if let tool = CanvasTool(rawValue: raw), let canvas {
                canvas.setEditorTool(tool)
                await pause(0.3)
            } else {
                problems.append("unknown tool \(raw)")
            }
        }
        await show(surface)
        await pause(1.0)
        if let raw = value("-xwSplitWidth"), let width = Double(raw) {
            split(window, width: width) // The scene may have laid the window out again.
            await pause(0.3)
        }
        finish(nil)
    }

    private static func openDocument(for surface: Surface) async -> Bool {
        let model = AppModel.shared
        let kind = value("-xwDoc") ?? ownDocument(surface)
        if surface == .findInkTiming || surface == .findScanTiming { stalls.start() }
        let count = surface == .tabs ? 9 : surface == .libraryItems ? 4 : 1
        for _ in 0..<count {
            let before = model.tabs.count
            switch kind {
            case "pdf": model.newFromPDF()
            case "board": model.newWhiteboard()
            case "textpdf":
                // Four pages of real, searchable text (the `-xwPdfText` fixture).
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("find-shot.pdf")
                guard (try? TextPdf.write(pageCount: 4, to: url)) != nil else { return false }
                model.importExternal(url)
            case "outline":
                guard let url = outlinedPDF() else { return false }
                model.importExternal(url)
            case "damaged":
                // Three pages of handwriting, the second page's entry corrupted (spec §8).
                guard let url = damagedKallio() else { return false }
                model.importExternal(url)
            case "scan", "scan30", "scan100":
                // `scan`: page 1 has real text, pages 2-4 are pictures. The others are all pictures.
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("find-\(kind).pdf")
                let pages = kind == "scan" ? 4 : kind == "scan30" ? 30 : 100
                guard (try? ScanPdf.write(pageCount: pages, textPages: kind == "scan" ? [0] : [], to: url)) != nil else { return false }
                model.importExternal(url)
            case "handwriting", "handwriting50":
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(kind).xopp")
                guard let written = HandwritingFixture.document(pages: kind == "handwriting" ? 2 : 50),
                      let data = try? encodeXopp(written.saver.xml(written)),
                      (try? data.write(to: url)) != nil else { return false }
                model.importExternal(url)
            default: model.newBlank()
            }
            guard await wait(for: { model.tabs.count > before && model.openingText == nil }) else { return false }
        }
        guard await wait(for: { canvas?.view.window != nil && (canvas?.toolbar.bounds.width ?? 0) > 0 }) else {
            return false
        }
        // The progress screens have to catch the reading while it is still going.
        if ![.findInkProgress, .findInkWaiting, .findScanProgress].contains(surface) { await pause(1.0) }
        return true
    }

    private static func ownDocument(_ surface: Surface) -> String {
        let outlined: [Surface] = [.sidebarPages, .sidebarBookmarks, .sidebarBookmarksEmpty, .sidebarContents, .ribbons, .bookmarkToast]
        if outlined.contains(surface) { return "outline" }
        switch surface {
        case .whiteboard: return "board"
        case .findResults, .findEmpty, .pdfSelect: return "textpdf"
        case .findInk: return "handwriting"
        case .findInkProgress, .findInkWaiting, .findInkTiming: return "handwriting50"
        case .findScan, .findHud: return "scan"
        case .findScanProgress: return "scan30"
        case .findScanTiming: return "scan100"
        case .samePdf: return "pdf"
        case .damagedPage: return "damaged"
        default: return "blank"
        }
    }

    // MARK: - Surfaces

    private static func show(_ surface: Surface) async {
        if surface.staysOnLibrary {
            if surface == .signIn {
                NotificationCenter.default.post(name: sheetNotification, object: surface.rawValue)
            } else if surface.isAccountSettings {
                NotificationCenter.default.post(name: AppSettings.openNotification, object: nil)
                await pause(1.5)
            } else if surface == .accountDeleted {
                AccountDeletionController.shared.report = accountDeletionReport(.deleted)
            }
            return
        }
        guard let canvas else { return problems.append("no canvas") }
        let toolbar = canvas.toolbar
        // The colour surfaces show a full "recent colours" row.
        let colourSurfaces: [Surface] = [
            .colorEditor, .penPalette, .colorPicker, .colorPickerInvalid, .pencilColors, .textColors, .selectColors,
        ]
        if colourSurfaces.contains(surface) { seedRecentColors() }
        switch surface {
        case .editor, .whiteboard, .tabs, .library,
             .signIn, .account, .accountSignedOut, .accountDelete, .accountDeleteConfirm, .accountDeleted, .accessDenied:
            break
        case .pencilTools:
            canvas.pencil.debugTriggerSqueeze()
        case .pencilInk:
            canvas.pencil.debugTriggerTap(.showInkAttributes)
        case .splineBar:
            canvas.setEditorTool(.shape)
            await pause(0.3)
            canvas.setSplineBarVisible(true)
        case .shareError, .missingStrip, .missingDialog:
            canvas.debugShowNotice(surface.rawValue)
        case .damagedPage:
            // Page 2 holds the damaged page: show it centred, and let the tiles and its note land.
            canvas.jumpToPage(1)
            await pause(0.5)
            if canvas.scrollView.placements.indices.contains(1) {
                let place = canvas.scrollView.placements[1]
                let zoom = canvas.scrollView.zoomScale
                let centerY = CGFloat(place.y + place.height / 2) * zoom - canvas.scrollView.bounds.height / 2
                let minY = -canvas.scrollView.contentInset.top
                let maxY = max(minY, canvas.scrollView.contentSize.height - canvas.scrollView.bounds.height + canvas.scrollView.contentInset.bottom)
                canvas.scrollView.setContentOffset(
                    CGPoint(x: canvas.scrollView.contentOffset.x, y: min(max(centerY, minY), maxY)),
                    animated: false
                )
                canvas.sync(.settled)
            }
            await pause(1.0)
            if canvas.damagedOverlays[1] == nil {
                problems.append("no damaged-page overlay on page 2")
            }
        case .sidebarSelect:
            canvas.runPageCommand(.insertAfter)
            await pause(0.5)
            canvas.runPageCommand(.sidebar)
            await pause(0.3)
            canvas.pageSidebar.selecting = true
            canvas.pageSidebar.selected = [0]
            canvas.pageSidebar.reload()
        case .samePdf:
            // The harness opened the bundled PDF once: opening it again asks what to do.
            AppModel.shared.newFromPDF()
            if !(await wait(for: { AppModel.shared.pendingSamePdf != nil })) { problems.append("no same-PDF dialog") }
        case .about:
            let about = UIHostingController(rootView: NavigationStack { AboutLicencesView() })
            about.modalPresentationStyle = .formSheet
            canvas.present(about, animated: true)
        case .libraryItems:
            AppModel.shared.closeEditor()
            let shown = await wait(for: {
                if case .library = AppModel.shared.route { return true }
                return false
            })
            if !shown { problems.append("library did not show") }
        case .pen:
            await openOptions(.pen)
        case .highlighter:
            await openOptions(.highlighter)
        case .eraser:
            await openOptions(.eraser)
        case .shapes:
            await openOptions(.shape)
        case .text:
            await openOptions(.text)
        case .select:
            await openOptions(.select)
        case .selection:
            let ink = Rgba(r: 0x33, g: 0x33, b: 0xcc)
            let box = shapeStroke(.rect, Pt(x: 150, y: 150), Pt(x: 330, y: 260), ink, 2.26)
            canvas.selection.paste(elements: [.stroke(box)])
        case .pdfSelect:
            // The Select tool after a hold on "Momentum" and a drag along the line (`TextPdf`).
            canvas.setEditorTool(.select)
            guard await wait(for: { canvas.hasPdfText(page: 0, x: 90, y: 155) }) else {
                return problems.append("no PDF text")
            }
            canvas.beginPdfSelection(page: 0, x: 90, y: 155)
            canvas.extendPdfSelection(page: 0, x: 250, y: 155)
            canvas.endPdfSelection(cancelled: false)
        case .colorEditor:
            await openPresetEditor("preset-color-0", ColorPopover.self)
        case .sizeEditor:
            await openPresetEditor("preset-size-1", SizeControl.self)
        case .penPalette:
            await openOptions(.pen)
            tap("colour-button")
        case .colorPicker, .colorPickerInvalid:
            await openOptions(.pen)
            let palette = toolbar.popover.palette
            tap("colour-button")
            await pause(0.3)
            palette.onCustom?()
            guard await wait(seconds: 4, for: { colorPicker != nil }) else {
                return problems.append("colour picker did not open")
            }
            await pause(0.3)
            // A new colour (old and new side by side), or a code that is not one.
            colorPicker?.debugType(surface == .colorPickerInvalid ? "#12zz" : "#12ab9f")
        case .pencilColors:
            canvas.pencil.debugTriggerTap(.showColorPalette)
        case .textColors:
            await openOptions(.text)
        case .selectColors:
            await openOptions(.select)
        case .stabiliserMenu:
            await openOptions(.pen)
            openMenu(toolbar.popover.stabilizer)
        case .more:
            tap("more-tools")
        case .ruler:
            tap("more-tools")
            await pause(0.2)
            tap("tool-ruler")
        case .zoom:
            tap("zoom")
        case .share:
            tap("toolbar-share")
        case .fileMenu:
            if let button = control("tool-options") as? UIButton {
                openMenu(button)
            } else {
                problems.append("no File button")
            }
        case .sidebarPages, .sidebarOutline, .sidebarContents, .sidebarBookmarks, .sidebarBookmarksEmpty:
            if surface == .sidebarPages || surface == .sidebarBookmarks { bookmarkDemo(canvas) }
            canvas.runPageCommand(.sidebar)
            await pause(0.3)
            if surface == .sidebarOutline || surface == .sidebarContents { canvas.pageSidebar.select(.outline) }
            if surface == .sidebarContents {
                await pause(0.3)
                expandContents(canvas)
            }
            if surface == .sidebarBookmarks || surface == .sidebarBookmarksEmpty { canvas.pageSidebar.select(.bookmarks) }
            await pause(0.5)
            checkRibbons(canvas)
        case .ribbons, .bookmarkToast:
            // Zoomed out so that page 1 (not bookmarked) and page 2 (bookmarked) are both in view.
            canvas.zoom(by: 0.5)
            // A short, wide window needs to go further.
            if canvas.view.bounds.width > canvas.view.bounds.height { canvas.zoom(by: 0.5) }
            await pause(0.5)
            canvas.toggleBookmark(1)
            if surface == .bookmarkToast {
                // The ribbon's own activation, as VoiceOver (or a tap) performs it.
                if !activateRibbon(canvas, page: 3) { canvas.toggleBookmark(2, announce: true) }
                canvas.showBookmarkToast("Page 3 bookmarked", hold: true)
            }
            await pause(0.5)
            checkRibbons(canvas)
        case .layers:
            canvas.runPageCommand(.layers)
        case .find:
            canvas.openFind()
        case .findResults, .findEmpty:
            await showFind(surface)
        case .findInk:
            await showInk()
        case .findInkProgress, .findInkWaiting:
            await showInkReading(surface)
        case .findInkTiming:
            await timeInk()
        case .findScan:
            await showScan()
        case .findScanProgress:
            await showScanReading()
        case .findScanTiming:
            await timeScan()
        case .findHud:
            await showFindHud()
        case .latex:
            canvas.setEditorTool(.latex)
            if let dialog = canvas.view.subviews.compactMap({ $0 as? LatexDialog }).first {
                canvas.view.bringSubviewToFront(dialog)
                dialog.present(source: "E = mc^2", updating: false, color: canvas.formulaColor)
            } else {
                problems.append("no LaTeX dialog")
            }
        case .settings:
            NotificationCenter.default.post(name: AppSettings.openNotification, object: nil)
        case .shortcuts:
            canvas.keyShortcuts()
        case .addPage:
            canvas.presentTemplatePicker(after: 0)
        case .pagePaper:
            canvas.presentPaperPicker(for: 0)
        case .deletePage:
            canvas.runPageCommand(.insertAfter)
            await pause(0.5)
            canvas.askDeletePage(0)
        case .blankSheet, .tips:
            NotificationCenter.default.post(name: sheetNotification, object: surface.rawValue)
        }
    }

    private static func seedRecentColors() {
        let samples = ["#12ab9f", "#7b2d8e", "#c2410c", "#0f4c81", "#84cc16", "#f472b6", "#78350f", "#334155"]
        for raw in samples.reversed() {
            if let input = parseHexInput(raw) { RecentColors.note(input.color) }
        }
    }

    private static var colorPicker: ColorPickerController? {
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top as? ColorPickerController
    }

    /// FND-04..06 through the real controls, checking the find state on the way: the toolbar
    /// button, typing, the results toggle, the source filter and a tap on a row.
    private static func showFind(_ surface: Surface) async {
        guard let canvas else { return }
        // A typed note above the PDF's own text on page 1, so one row is a Typed one.
        let ink = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        let note = createText(x: 72, y: 40, text: "Revise momentum before Friday", font: "Sans", size: 14, color: ink)
        _ = try? insertElements(canvas.document, pageIndex: 0, elements: [note])
        // Not `redraw`: that turns on the debug bridge's tile hashing, far too slow on a 13-inch.
        canvas.invalidatePageTiles(0)
        canvas.markFrameDirty()
        canvas.sync(.settled)
        await openResults(canvas, query: surface == .findEmpty ? "zebra" : "momentum")
        let field = canvas.findBar.field

        func fact(_ key: String) -> Any? { canvas.findDebugFacts[key] }
        await wait(for: { fact("findSearching") as? Bool == false })
        await pause(0.5)
        expect(fact("findResultsOpen") as? Bool == true, "results not open")
        guard surface == .findResults else {
            expect(fact("findCount") as? Int == 0, "matches for a word that is not there")
            let empty = descendants(of: canvas.findResults, UILabel.self)
                .first { $0.accessibilityIdentifier == "find-results-empty" }
            expect(empty?.isHidden == false && empty?.text == "No matches", "no empty state")
            return
        }
        expect(fact("findCount") as? Int == 5, "count \(String(describing: fact("findCount")))")
        expect(fact("findRowPages") as? [Int] == [0, 1, 2, 3], "row pages \(String(describing: fact("findRowPages")))")
        expect(fact("findRowCounts") as? [Int] == [2, 1, 1, 1], "row counts \(String(describing: fact("findRowCounts")))")
        expectCurrentVisible(canvas, "first match, at the top of page 1, is hidden")

        guard let filter = descendants(of: canvas.findResults, UISegmentedControl.self).first,
              let table = descendants(of: canvas.findResults, UITableView.self).first else {
            return expect(false, "no filter or list")
        }
        expect(filter.numberOfSegments == 3, "segments \(filter.numberOfSegments)")
        filter.selectedSegmentIndex = 1
        filter.sendActions(for: .valueChanged)
        await pause(0.3)
        expect(fact("findSource") as? String == "text" && fact("findCount") as? Int == 5, "Text filter lost hits")
        expect(UserDefaults.standard.string(forKey: FindResultsPanel.defaultsKey) == "text", "filter not stored")
        filter.selectedSegmentIndex = 0
        filter.sendActions(for: .valueChanged)
        await pause(0.3)

        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 1, section: 0))
        await pause(1.5)
        expect(fact("findCurrentPage") as? Int == 1, "row tap did not go to page 2")
        expect(fact("findCurrentVisible") as? Bool == true, "current match is hidden")
        expect(fact("findResultsOpen") as? Bool == true, "row tap closed the list")
        expect(!field.isFirstResponder, "keyboard still up after a row tap")
        let ids = table.visibleCells.compactMap(\.accessibilityIdentifier)
        expect(ids.contains("find-result-2"), "row ids \(ids)")
        await checkThumbnails(canvas)
    }

    /// Open Find, type the query and open the results list, through the real controls.
    private static func openResults(_ canvas: CanvasViewController, query: String) async {
        // The button folds away on a narrow bar; File → Find… opens the same bar.
        if let button = control("toolbar-find"), !button.isHidden {
            button.sendActions(for: .touchUpInside)
        } else {
            canvas.openFind()
        }
        await pause(0.8)
        expect(canvas.findBar.field.isFirstResponder, "find field not focused")
        type(canvas, query)
        let toggle = descendants(of: canvas.findBar, UIButton.self)
            .first { $0.accessibilityIdentifier == "find-results-toggle" }
        toggle?.sendActions(for: .touchUpInside)
        expect(toggle != nil, "no results toggle")
    }

    private static func type(_ canvas: CanvasViewController, _ query: String) {
        canvas.findBar.field.text = query
        canvas.findBar.field.sendActions(for: .editingChanged)
    }

    private static func choose(_ canvas: CanvasViewController, segment: Int) {
        guard let filter = descendants(of: canvas.findResults, UISegmentedControl.self).first,
              segment < filter.numberOfSegments else { return expect(false, "no source filter") }
        filter.selectedSegmentIndex = segment
        filter.sendActions(for: .valueChanged)
    }

    /// Nothing outside the window, and no filter title, status or hint cut off.
    private static func checkFindLayout(_ canvas: CanvasViewController) {
        for (name, view) in [("find bar", canvas.findBar as UIView), ("results", canvas.findResults as UIView)] {
            expect(canvas.view.bounds.insetBy(dx: -0.5, dy: -0.5).contains(view.frame), "\(name) outside the window \(view.frame)")
        }
        expect(!canvas.findBar.frame.intersects(canvas.findResults.frame), "the list covers the find bar")
        if let filter = descendants(of: canvas.findResults, UISegmentedControl.self).first {
            let room = filter.bounds.width / CGFloat(max(1, filter.numberOfSegments))
            for index in 0..<filter.numberOfSegments {
                let title = filter.titleForSegment(at: index) ?? ""
                let wide = (title as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 13, weight: .semibold)]).width
                expect(wide + 6 <= room, "filter title \(title) does not fit")
            }
        }
        for label in descendants(of: canvas.findBar, UILabel.self) where !label.isHidden {
            guard label.accessibilityIdentifier == "find-hint" else { continue }
            let needed = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude)).height
            expect(needed <= label.bounds.height + 0.5, "hint cut off")
        }
    }

    /// Every row on screen gets its page thumbnail.
    private static func checkThumbnails(_ canvas: CanvasViewController) async {
        if canvas.document.isWhiteboard { return }
        await wait(seconds: 8) { canvas.findResults.pagesWithoutThumbnail.isEmpty }
        let missing = canvas.findResults.pagesWithoutThumbnail
        expect(missing.isEmpty, "rows without a thumbnail: pages \(missing.map { $0 + 1 })")
    }

    /// The current match is on screen and clear of the bar and the list; says where they all are
    /// when it is not. While the keyboard is up a short window may not hold the match and the list
    /// at once, so the list is then allowed over it.
    private static func expectCurrentVisible(_ canvas: CanvasViewController, _ problem: String) {
        guard canvas.findDebugFacts["findCurrentVisible"] as? Bool != true else { return }
        let typing = canvas.findBar.field.isFirstResponder
        let box = canvas.findDebugFacts["findCurrentBox"] as? [Double] ?? []
        let page = canvas.findDebugFacts["findCurrentPage"] as? Int ?? -1
        var match = CGRect.null
        if box.count == 4, canvas.scrollView.pageViews.indices.contains(page) {
            let local = CGRect(x: box[0], y: box[1], width: box[2] - box[0], height: box[3] - box[1])
            match = canvas.scrollView.pageViews[page].convert(local, to: canvas.view)
        }
        let room = canvas.findResultsBottom - match.maxY - 8
        if typing, room < FindResultsPanel.minimumHeight, !match.isNull,
           !match.intersects(canvas.findBar.frame), match.maxY <= canvas.findResultsBottom + 8 {
            return
        }
        problems.append("\(problem) (keyboard \(typing) foot \(Int(canvas.findResultsBottom)) match \(match.integral) bar \(canvas.findBar.frame.integral) "
            + "list \(canvas.findResults.frame.integral) inset \(Int(canvas.scrollView.contentInset.top)) "
            + "offsetY \(Int(canvas.scrollView.contentOffset.y)))")
    }

    private static func fact(_ canvas: CanvasViewController, _ key: String) -> Any? {
        canvas.findDebugFacts[key]
    }

    private static func counts(_ canvas: CanvasViewController) -> [String: Int] {
        fact(canvas, "findCountBySource") as? [String: Int] ?? [:]
    }

    private static func waitForInk(_ canvas: CanvasViewController, seconds: Double = 180) async -> Bool {
        await wait(seconds: seconds) {
            guard let ink = canvas.findInk else { return false }
            return ink.total > 0 && ink.done == ink.total
        }
    }

    /// `FND-06` Handwriting and `FND-07`: both fixture pages found, by their handwriting.
    private static func showInk() async {
        guard let canvas else { return }
        guard await waitForInk(canvas) else {
            return expect(false, "handwriting not read: \(canvas.findInk?.done ?? -1) of \(canvas.findInk?.total ?? -1)")
        }
        expect(canvas.findInk?.total == 2, "pages with ink \(canvas.findInk?.total ?? -1)")
        await openResults(canvas, query: "momentum")
        await wait(for: { fact(canvas, "findInkSearching") as? Bool == false && !counts(canvas).isEmpty })
        choose(canvas, segment: 2)
        await pause(0.8)
        expect(fact(canvas, "findSource") as? String == "handwriting", "filter not Handwriting")
        expect(Set(counts(canvas).keys) == ["handwriting"], "sources \(counts(canvas))")
        expect((counts(canvas)["handwriting"] ?? 0) >= 2, "handwriting hits \(counts(canvas))")
        expect(fact(canvas, "findRowPages") as? [Int] == [0, 1], "row pages \(String(describing: fact(canvas, "findRowPages")))")
        expect((fact(canvas, "findPainted") as? Int ?? 0) >= 1, "nothing highlighted")
        guard let table = descendants(of: canvas.findResults, UITableView.self).first else { return expect(false, "no list") }
        let labels = table.visibleCells.compactMap(\.accessibilityLabel)
        expect(labels.count == 2 && labels.allSatisfy { $0.contains(", Handwriting.") }, "row chips \(labels)")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 1, section: 0))
        await pause(1.5)
        expect(fact(canvas, "findCurrentPage") as? Int == 1, "row tap did not go to page 2")
        expect(fact(canvas, "findCurrentVisible") as? Bool == true, "current match is hidden")
        // The words of the first page are highlighted where they were written (line 6 of 8).
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        await pause(1.5)
        let box = fact(canvas, "findCurrentBox") as? [Double] ?? []
        expect(box.count == 4 && box[1] > 300 && box[3] < 360 && box[0] < 80, "highlight box \(box)")
        expect(fact(canvas, "findCurrentVisible") as? Bool == true, "current match is hidden (page 1)")
        await checkThumbnails(canvas)
        checkFindLayout(canvas)
    }

    /// `FND-08`: searching while pages are still being read. The reading is held for the picture.
    private static func showInkReading(_ surface: Surface) async {
        guard let canvas else { return }
        canvas.findInk?.setPaused(.harness, true)
        await openResults(canvas, query: "momentum")
        guard let ink = canvas.findInk else { return expect(false, "no index") }
        // A few pages, then hold still.
        ink.setPaused(.harness, false)
        await wait(seconds: 120) { ink.done >= 4 }
        ink.setPaused(.harness, true)
        await pause(1.5)
        expect(ink.total == 50 && ink.done < 50, "progress \(ink.done) of \(ink.total)")
        let hint = descendants(of: canvas.findBar, UILabel.self).first { $0.accessibilityIdentifier == "find-hint" }
        let reading = "Reading handwriting… \(ink.done) of 50 pages"
        expect(hint?.text == reading, "status line \(hint?.text ?? "none"), wanted \(reading)")
        let early = counts(canvas)["handwriting"] ?? 0
        expect(early >= 1, "pages already read were not searched")
        expectCurrentVisible(canvas, "current match is hidden while reading")

        // More pages arrive: the list grows and the current match stays where it was.
        let page = fact(canvas, "findCurrentPage") as? Int ?? -1
        let before = ink.done
        ink.setPaused(.harness, false)
        await wait(seconds: 120) { ink.done >= before + 4 }
        ink.setPaused(.harness, true)
        await pause(1.5)
        expect((counts(canvas)["handwriting"] ?? 0) > early, "results did not update while reading")
        expect(fact(canvas, "findCurrentPage") as? Int == page, "current match moved")

        // A word that is nowhere: say that reading is not finished.
        type(canvas, "zyzzyva")
        await pause(1.0)
        let empty = descendants(of: canvas.findResults, UILabel.self)
            .first { $0.accessibilityIdentifier == "find-results-empty" }
        expect(empty?.text == "No matches yet — still reading handwriting", "empty text \(empty?.text ?? "none")")
        if surface == .findInkProgress {
            type(canvas, "momentum")
            await pause(1.0)
        }
        // The keyboard would hide the list in landscape.
        canvas.findBar.field.resignFirstResponder()
        await pause(0.8)
        await checkThumbnails(canvas)
        checkFindLayout(canvas)
    }

    /// Spec §8: opening a 50-page handwritten notebook to every page read, the longest the main
    /// thread was held meanwhile, and one page read again after an edit.
    private static func timeInk() async {
        guard let canvas, let ink = canvas.findInk else { return expect(false, "no index") }
        stalls.markOpened()
        guard await waitForInk(canvas, seconds: 300) else {
            return expect(false, "handwriting not read: \(ink.done) of \(ink.total)")
        }
        let (all, after) = stalls.stop()
        let indexed = ink.indexedMilliseconds ?? -1

        let started = Date()
        let line = Stroke(tool: "pen", color: black, width: 1.41, points: [
            StrokePoint(x: 60, y: 700, z: -1), StrokePoint(x: 120, y: 712, z: -1),
        ])
        _ = try? insertElements(canvas.document, pageIndex: 0, elements: [.stroke(line)])
        ink.documentChanged()
        await wait(seconds: 30) { ink.done < ink.total }
        _ = await waitForInk(canvas, seconds: 60)
        let again = Date().timeIntervalSince(started)

        let timing = String(
            format: "FIND-TIMING app-ink50 openToIndexed=%dms maxStall=%.0fms maxStallAfterOpen=%.0fms editToReread=%.2fs (1.5s debounce)",
            indexed, all, after, again
        )
        print(timing)
        extras.append("note=\(timing)")
    }

    private static func waitForScans(_ canvas: CanvasViewController, seconds: Double = 180) async -> Bool {
        await wait(seconds: seconds) {
            guard let scan = canvas.findScan else { return false }
            return scan.total > 0 && scan.done == scan.total
        }
    }

    private static func readingHint(_ canvas: CanvasViewController) -> UILabel? {
        descendants(of: canvas.findBar, UILabel.self).first { $0.accessibilityIdentifier == "find-hint" }
    }

    /// `FND-09`: one text page and three scanned ones, all found; scans count as Text.
    private static func showScan() async {
        guard let canvas else { return }
        guard await waitForScans(canvas) else {
            return expect(false, "scans not read: \(canvas.findScan?.done ?? -1) of \(canvas.findScan?.total ?? -1)")
        }
        expect(canvas.findScan?.total == 3, "scanned pages \(canvas.findScan?.total ?? -1)")
        await openResults(canvas, query: "momentum")
        await wait(for: { counts(canvas)["scan"] != nil && counts(canvas)["pdf"] != nil })
        await pause(0.8)
        expect(counts(canvas) == ["pdf": 1, "scan": 3], "sources \(counts(canvas))")
        expectCurrentVisible(canvas, "first match is hidden")
        expect(readingHint(canvas)?.isHidden != false, "reading line still shown: \(readingHint(canvas)?.text ?? "")")
        choose(canvas, segment: 1)
        await pause(0.4)
        expect(fact(canvas, "findCount") as? Int == 4, "Text filter count \(String(describing: fact(canvas, "findCount")))")
        choose(canvas, segment: 2)
        await pause(0.4)
        expect(fact(canvas, "findCount") as? Int == 0, "Handwriting filter found scans")
        choose(canvas, segment: 0)
        await pause(0.4)
        guard let table = descendants(of: canvas.findResults, UITableView.self).first else { return expect(false, "no list") }
        expect(fact(canvas, "findRowPages") as? [Int] == [0, 1, 2, 3], "row pages \(String(describing: fact(canvas, "findRowPages")))")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 2, section: 0))
        await pause(1.5)
        expect(fact(canvas, "findCurrentPage") as? Int == 2, "row tap did not go to page 3")
        expect(fact(canvas, "findCurrentVisible") as? Bool == true, "current match is hidden")
        // Over the picture's second line (drawn at y 144 pt, 18 pt type).
        let box = fact(canvas, "findCurrentBox") as? [Double] ?? []
        expect(box.count == 4 && box[0] < 80 && box[1] > 135 && box[3] < 172, "highlight box \(box)")
        let labels = table.visibleCells.compactMap(\.accessibilityLabel)
        expect(labels.contains { $0.hasPrefix("Page 3, 1 match, Scan.") }, "row chips \(labels)")
        await checkThumbnails(canvas)
        checkFindLayout(canvas)
    }

    /// "Reading scanned pages… N of 30", held for the picture.
    private static func showScanReading() async {
        guard let canvas else { return }
        await wait(seconds: 60) { canvas.findScan != nil }
        guard let scan = canvas.findScan else { return expect(false, "no scan reading") }
        scan.setPaused(.harness, true)
        await openResults(canvas, query: "momentum")
        scan.setPaused(.harness, false)
        await wait(seconds: 120) { scan.done >= 3 }
        scan.setPaused(.harness, true)
        await pause(1.5)
        expect(scan.total == 30 && scan.done < 30, "progress \(scan.done) of \(scan.total)")
        let reading = "Reading scanned pages… \(scan.done) of 30"
        expect(readingHint(canvas)?.text == reading, "status line \(readingHint(canvas)?.text ?? "none"), wanted \(reading)")
        expect((counts(canvas)["scan"] ?? 0) >= 1, "pages already read were not searched")
        expectCurrentVisible(canvas, "current match is hidden while reading")
        type(canvas, "zyzzyva")
        await pause(1.0)
        let empty = descendants(of: canvas.findResults, UILabel.self)
            .first { $0.accessibilityIdentifier == "find-results-empty" }
        expect(empty?.text == "No matches yet — still reading scanned pages", "empty text \(empty?.text ?? "none")")
        type(canvas, "momentum")
        await pause(1.0)
        canvas.findBar.field.resignFirstResponder()
        await pause(0.8)
        await checkThumbnails(canvas)
        checkFindLayout(canvas)
    }

    /// Spec §8: a 100-page scanned PDF, opening to every page read.
    private static func timeScan() async {
        guard let canvas else { return }
        await wait(seconds: 60) { canvas.findScan != nil }
        stalls.markOpened()
        guard let scan = canvas.findScan, await waitForScans(canvas, seconds: 600) else {
            return expect(false, "scans not read: \(canvas.findScan?.done ?? -1) of \(canvas.findScan?.total ?? -1)")
        }
        let (all, after) = stalls.stop()
        expect(scan.total == 100, "scanned pages \(scan.total)")
        await openResults(canvas, query: "momentum")
        await wait(seconds: 30) { (counts(canvas)["scan"] ?? 0) >= 100 }
        await pause(0.5)
        expect(counts(canvas)["scan"] == 100, "scan hits \(counts(canvas))")
        let measured = scan.measured
        let timing = String(
            format: "FIND-TIMING app-scan100 openToIndexed=%dms perPage=%.0fms maxStall=%.0fms maxStallAfterOpen=%.0fms search=%.0fms",
            scan.indexedMilliseconds ?? -1,
            measured.pages > 0 ? measured.seconds / Double(measured.pages) * 1000 : -1,
            all, after, canvas.findLastSearchMilliseconds ?? -1
        )
        print(timing)
        extras.append("note=\(timing)")
    }

    /// The "Find" lines of the debug HUD, with handwriting, scanned pages and a search to report.
    private static func showFindHud() async {
        guard let canvas else { return }
        if let written = HandwritingFixture.document(pages: 2) {
            let ink = InkPageSnapshot(page: written.pages[0]).strokes.map { Element.stroke($0) }
            _ = try? insertElements(canvas.document, pageIndex: 0, elements: ink)
            canvas.findInk?.documentChanged()
            canvas.invalidatePageTiles(0)
            canvas.markFrameDirty()
            canvas.sync(.settled)
        }
        _ = await waitForInk(canvas, seconds: 120)
        _ = await waitForScans(canvas)
        canvas.showLatency = true
        canvas.hud.setShown(true)
        await openResults(canvas, query: "momentum")
        await pause(2.0)
        canvas.findBar.field.resignFirstResponder()
        canvas.closeFind()
        canvas.hud.refresh(force: true)
        await pause(0.6)
        let text = canvas.hud.label.text ?? ""
        expect(text.contains("Find: handwriting 1/1, scanned 3/3"), "HUD \(text)")
        expect(text.contains("all read in ") && !text.contains("all read in —"), "HUD time \(text)")
        expect(!text.contains("search —"), "HUD search time \(text)")
        expect(canvas.hud.label.sizeThatFits(CGSize(width: canvas.hud.label.bounds.width, height: 400)).height
            <= canvas.hud.label.bounds.height + 0.5, "HUD cut off")
    }

    private static func expect(_ condition: Bool, _ problem: String) {
        if !condition { problems.append(problem) }
    }

    private static func descendants<T: UIView>(of view: UIView, _ type: T.Type) -> [T] {
        view.subviews.flatMap { child in
            (child as? T).map { [$0] } ?? descendants(of: child, type)
        }
    }

    // MARK: - Bookmarks and contents (PDF-09, PDF-10)

    /// Page 2 bookmarked with a name, page 3 without one.
    private static func bookmarkDemo(_ canvas: CanvasViewController) {
        let pages = canvas.document.pages
        guard pages.count >= 3 else { return canvas.toggleBookmark(0) }
        canvas.bookmarks.set(pages[1], label: "Momentum worked example", pages: pages)
        canvas.toggleBookmark(2)
        canvas.ribbons.update()
    }

    /// A three-page PDF with long and nested headings.
    private static func outlinedPDF() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Mechanics notes.pdf")
        guard (try? TextPdf.write(pageCount: 3, to: url)) != nil, let document = PDFDocument(url: url) else { return nil }
        func entry(_ title: String, page: Int) -> PDFOutline? {
            guard let target = document.page(at: page) else { return nil }
            let item = PDFOutline()
            item.label = title
            item.destination = PDFDestination(page: target, at: CGPoint(x: 0, y: target.bounds(for: .mediaBox).height))
            return item
        }
        guard let first = entry("1. Forces and motion", page: 0),
              let nested = entry("1.1 Conservation of momentum in collisions and explosions", page: 1),
              let second = entry("2. Work, energy and power", page: 2) else { return nil }
        let root = PDFOutline()
        root.insertChild(first, at: 0)
        first.insertChild(nested, at: 0)
        root.insertChild(second, at: 1)
        document.outlineRoot = root
        return document.write(to: url) ? url : nil
    }

    /// Three pages of handwriting as a `.kallio` file whose page 2 entry is corrupted: its CRC no
    /// longer matches, so the page shows its paper and the damaged-page note (spec §8).
    private static func damagedKallio() -> URL? {
        guard let document = HandwritingFixture.document(pages: 3), document.pages.count == 3 else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("damaged-page.kallio")
        do {
            try? FileManager.default.removeItem(at: url)
            _ = try KallioNotebook.create(
                at: url,
                from: document,
                notebookId: nil,
                input: KallioSaveInput(title: "Damaged page", generator: "shots")
            )
            var bytes = try Data(contentsOf: url)
            let name = "pages/\(document.pages[1].id).kpage"
            guard let range = bytes.range(of: Data(name.utf8)), range.lowerBound >= 30 else { return nil }
            // The local header is 30 bytes before the name; the extra field follows the name.
            let header = range.lowerBound - 30
            guard bytes[header] == 0x50, bytes[header + 1] == 0x4B, bytes[header + 2] == 0x03,
                  bytes[header + 3] == 0x04 else { return nil }
            let extra = Int(bytes[header + 28]) | Int(bytes[header + 29]) << 8
            let dataStart = range.upperBound + extra
            guard dataStart + 2 < bytes.count else { return nil }
            bytes[dataStart + 1] ^= 0xFF
            try bytes.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    private static func expandContents(_ canvas: CanvasViewController) {
        func search(_ view: UIView) -> UIButton? {
            if let button = view as? UIButton, button.accessibilityLabel?.hasPrefix("Expand ") == true { return button }
            return view.subviews.lazy.compactMap(search).first
        }
        guard let button = search(canvas.pageSidebar.outlinePanel) else { return problems.append("nothing to expand") }
        button.sendActions(for: .touchUpInside)
    }

    private static func activateRibbon(_ canvas: CanvasViewController, page: Int) -> Bool {
        let ribbon = canvas.ribbons.layerView.subviews.first { $0.accessibilityIdentifier == "page-ribbon-\(page)" }
        return ribbon?.accessibilityActivate() ?? false
    }

    /// In the live view tree: a finger is claimed by every ribbon that the toolbar and the sidebar leave
    /// uncovered (worked out from their frames, not from the app's own hit test), a pencil by none.
    private static func checkRibbons(_ canvas: CanvasViewController) {
        canvas.view.layoutIfNeeded()
        canvas.ribbons.update()
        var claimed = 0
        for (page, box) in canvas.ribbons.targets {
            let centre = CGPoint(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
            if canvas.ribbons.page(at: centre, contact: .pencil) != nil {
                problems.append("pencil claimed on ribbon \(page + 1)")
            }
            let underToolbar = !canvas.toolbar.isHidden && centre.y < canvas.toolbar.frame.maxY
            let underSidebar = !canvas.pageSidebar.isHidden && canvas.pageSidebar.frame.contains(centre)
            guard canvas.view.bounds.contains(centre), !underToolbar, !underSidebar else { continue }
            if canvas.ribbons.page(at: centre, contact: .finger) == page {
                claimed += 1
            } else {
                problems.append("finger not claimed on ribbon \(page + 1)")
            }
        }
        if claimed == 0 { problems.append("no ribbon takes a finger") }
        let list = canvas.ribbons.targets.keys.sorted().map { String($0 + 1) }.joined(separator: ",")
        print("xw-shot ribbons: pages [\(list)], finger claims \(claimed)")
        extras.append("ribbons=\(list)")
        extras.append("fingerClaims=\(claimed)")
    }

    /// Selects `tool` and leaves its options showing, as a first and second tap would.
    private static func openOptions(_ tool: CanvasTool) async {
        guard let canvas else { return }
        let toolbar = canvas.toolbar
        var open: Bool { !toolbar.popover.isHidden || !toolbar.pill.isHidden }
        if toolbar.tools.tool != tool {
            canvas.setEditorTool(tool)
            await pause(0.3)
        }
        if !open {
            let identifier = tool == .shape ? "tool-shapes" : "tool-\(tool.rawValue)"
            tap(identifier)
            await pause(0.3)
        }
        if !open { problems.append("options did not open for \(tool.rawValue)") }
    }

    /// A favourite slot opens its editor when tapped while already in use.
    private static func openPresetEditor<T: UIView>(_ identifier: String, _ type: T.Type) async {
        guard let canvas else { return }
        // Narrow bars keep the favourites inside the Pen options.
        if canvas.toolbar.bounds.width < EditorToolbar.widePresets {
            await openOptions(.pen)
        }
        for _ in 0..<2 {
            if visible(type) { return }
            tap(identifier)
            await pause(0.4)
        }
        if !visible(type) { problems.append("editor did not open for \(identifier)") }
    }

    private static func openMenu(_ button: UIButton) {
        if #available(iOS 17.4, *) {
            button.performPrimaryAction()
        } else {
            problems.append("menus need iOS 17.4")
        }
    }

    private static func tap(_ identifier: String) {
        guard let button = control(identifier) else {
            problems.append("no control \(identifier)")
            return
        }
        button.sendActions(for: .touchUpInside)
    }

    /// The control with this identifier, on the bar or folded away in one of its popovers.
    private static func control(_ identifier: String) -> UIControl? {
        guard let canvas else { return nil }
        func search(_ view: UIView) -> UIControl? {
            if let control = view as? UIControl, control.accessibilityIdentifier == identifier { return control }
            for child in view.subviews {
                if let found = search(child) { return found }
            }
            return nil
        }
        return search(canvas.toolbar)
    }

    private static func visible<T: UIView>(_ type: T.Type) -> Bool {
        guard let window else { return false }
        func search(_ view: UIView) -> Bool {
            if view.isHidden { return false }
            if view is T { return true }
            return view.subviews.contains(where: search)
        }
        return search(window)
    }

    // MARK: - Window

    private static var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private static var window: UIWindow? {
        scene?.windows.first { $0 !== backdrop && $0.rootViewController != nil }
    }

    private static var canvas: CanvasViewController? {
        guard let id = AppModel.shared.activeTabId else { return nil }
        return AppModel.shared.canvasController(for: id)
    }

    private static func rotate(_ window: UIWindow, to name: String) async {
        guard let scene = window.windowScene else { return problems.append("no scene") }
        let landscape = name == "landscape"
        if scene.interfaceOrientation.isLandscape == landscape { return }
        let mask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            print("xw-shot rotate failed: \(error.localizedDescription)")
        }
        window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if !(await wait(seconds: 4, for: { scene.interfaceOrientation.isLandscape == landscape })) {
            problems.append("did not rotate to \(name)")
        }
        await pause(0.8)
    }

    /// The app's window narrowed to `width` at the leading edge, grey beside it.
    private static func split(_ window: UIWindow, width: Double) {
        guard let scene = window.windowScene else { return }
        let full = scene.coordinateSpace.bounds
        if backdrop == nil {
            let grey = UIWindow(windowScene: scene)
            grey.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue - 1)
            grey.backgroundColor = UIColor(white: 0.5, alpha: 1)
            grey.rootViewController = UIViewController()
            grey.rootViewController?.view.backgroundColor = grey.backgroundColor
            grey.isUserInteractionEnabled = false
            grey.isHidden = false
            backdrop = grey
        }
        backdrop?.frame = full
        window.traitOverrides.horizontalSizeClass = .compact
        window.frame = CGRect(x: 0, y: 0, width: width, height: full.height)
        window.clipsToBounds = true
        window.layoutIfNeeded()
    }

    // MARK: - Ready file

    private static var readyFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("xw-shot-ready.txt")
    }

    private static func finish(_ failure: String?) {
        if let failure { problems.append(failure) }
        let bounds = window?.bounds.size ?? .zero
        let landscape = scene?.interfaceOrientation.isLandscape == true
        write([
            "status=\(problems.isEmpty ? "ok" : "problem")",
            "problems=\(problems.joined(separator: "; "))",
            "window=\(Int(bounds.width))x\(Int(bounds.height))",
            "orientation=\(landscape ? "landscape" : "portrait")",
            "style=\(window?.traitCollection.userInterfaceStyle == .dark ? "dark" : "light")",
            "contentSize=\(UIApplication.shared.preferredContentSizeCategory.rawValue)",
        ] + extras)
    }

    private static func write(_ lines: [String]) {
        try? (lines.joined(separator: "\n") + "\n").write(to: readyFile, atomically: true, encoding: .utf8)
    }

    // MARK: - Waiting

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    @discardableResult
    private static func wait(seconds: Double = 10, for condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { return false }
            await pause(0.1)
        }
        return true
    }
}

/// The longest gap between display frames, as a measure of how long the main thread was held.
@MainActor
private final class StallMonitor: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var longest = 0.0
    private var longestAfterOpen = 0.0
    private var openedAt: CFTimeInterval?

    func start() {
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    /// The editor is up: gaps from two seconds after this are counted on their own too.
    func markOpened() {
        openedAt = CACurrentMediaTime()
    }

    /// Milliseconds: the longest gap overall, and the longest once opening was over.
    func stop() -> (Double, Double) {
        link?.invalidate()
        link = nil
        return (longest * 1000, longestAfterOpen * 1000)
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if let last {
            longest = max(longest, now - last)
            if let openedAt, last > openedAt + 2 { longestAfterOpen = max(longestAfterOpen, now - last) }
        }
        last = now
    }
}
#endif
