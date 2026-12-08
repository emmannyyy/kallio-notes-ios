import AppKit
import SwiftUI

/// The window's content: the 44 pt bar slot on top (card 005 fills it) and the canvas below.
final class EditorViewController: NSViewController, NSMenuItemValidation {
    static let barHeight: CGFloat = 44

    /// One per window, shared by the bar, the menus and (later) the canvas input.
    let state = EditorState()
    let barContainer = ColorFillView(fillColor: Palette.bar)
    let canvasContainer = ColorFillView(fillColor: Palette.canvasDesk)
    let canvasViewController = CanvasViewController()
    /// Set by the window controller; the view may load before the document is attached.
    var notebook: NotebookDocument? {
        didSet {
            if isViewLoaded, notebook !== oldValue { reloadNotebook() }
        }
    }

    private let hairline = ColorFillView(fillColor: Palette.line)
    private(set) var barHostingView: NSHostingView<EditorBar>?
    private var barHeightConstraint: NSLayoutConstraint!
    private var hairlineHeightConstraint: NSLayoutConstraint!
    /// A change of Hide toolbar in the Settings window reaches the bar through `EditorState`.
    private var settingsObserver: NSObjectProtocol?
    /// What the bar shows now, so a settings change that touches no bar setting does nothing.
    private var shownBarHidden = false

    override func loadView() {
        let root = DropView()
        root.onDragIn = { [weak self] info in
            self?.dropOperation(for: info) ?? []
        }
        root.onDrop = { [weak self] info in
            self?.performDrop(info) ?? false
        }
        view = root

        hairline.translatesAutoresizingMaskIntoConstraints = false
        barContainer.translatesAutoresizingMaskIntoConstraints = false
        canvasContainer.translatesAutoresizingMaskIntoConstraints = false
        barContainer.clipsToBounds = true

        addChild(canvasViewController)
        let canvas = canvasViewController.view
        canvas.translatesAutoresizingMaskIntoConstraints = false
        canvasContainer.addSubview(canvas)

        root.addSubview(barContainer)
        root.addSubview(hairline)
        root.addSubview(canvasContainer)

        barHeightConstraint = barContainer.heightAnchor.constraint(equalToConstant: Self.barHeight)
        hairlineHeightConstraint = hairline.heightAnchor.constraint(equalToConstant: 1)
        NSLayoutConstraint.activate([
            barContainer.topAnchor.constraint(equalTo: root.topAnchor),
            barContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            barContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            barHeightConstraint,

            hairline.topAnchor.constraint(equalTo: barContainer.bottomAnchor),
            hairline.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hairlineHeightConstraint,

            canvasContainer.topAnchor.constraint(equalTo: hairline.bottomAnchor),
            canvasContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            canvasContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvasContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            canvas.topAnchor.constraint(equalTo: canvasContainer.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: canvasContainer.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: canvasContainer.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: canvasContainer.bottomAnchor),
        ])

        installBar()
        canvasViewController.attachInput(state: state)
        applyBarHidden()
        settingsObserver = NotificationCenter.default.addObserver(
            forName: MacSettings.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.state.barHidden != self.shownBarHidden else { return }
            self.applyBarHidden()
        }
        if notebook != nil { reloadNotebook() }
    }

    deinit {
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
    }

    // MARK: - Bar

    private func installBar() {
        let bar = EditorBar(
            state: state,
            viewport: canvasViewController.viewport,
            send: { selector in NSApp.sendAction(selector, to: nil, from: nil) },
            goToPage: { [weak self] index in self?.goToPage(index) },
            refocus: { [weak self] in self?.focusCanvas() },
            showFileMenu: { [weak self] anchor in self?.showFileMenu(from: anchor) },
            showShareMenu: { [weak self] anchor in self?.showShareMenu(from: anchor) }
        )
        let hosting = NSHostingView(rootView: bar)
        // The bar is sized by its container, never by its content.
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        barContainer.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.topAnchor.constraint(equalTo: barContainer.topAnchor),
            hosting.leadingAnchor.constraint(equalTo: barContainer.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: barContainer.trailingAnchor),
            hosting.bottomAnchor.constraint(equalTo: barContainer.bottomAnchor),
        ])
        barHostingView = hosting
    }

    /// Collapses the bar (and its hairline) to nothing, so the canvas takes the space.
    private func applyBarHidden() {
        let hidden = state.barHidden
        shownBarHidden = hidden
        barHeightConstraint.constant = hidden ? 0 : Self.barHeight
        hairlineHeightConstraint.constant = hidden ? 0 : 1
        barContainer.isHidden = hidden
        hairline.isHidden = hidden
    }

    @objc func toggleEditorBar(_ sender: Any?) {
        state.barHidden.toggle()
        applyBarHidden()
    }

    /// Gives the keyboard back to the canvas: after the page field, and before undo / redo.
    func focusCanvas() {
        view.window?.makeFirstResponder(canvasViewController.documentView)
    }

    // MARK: - Menus

    private func showFileMenu(from anchor: NSView?) {
        guard let anchor else { return }
        BarMenus.fileMenu(barHidden: state.barHidden)
            .popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

    private func showShareMenu(from anchor: NSView?) {
        guard let anchor else { return }
        BarMenus.shareMenu()
            .popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

    // MARK: - Tools

    @objc func selectPenTool(_ sender: Any?) { choose(.pen) }
    @objc func selectHighlighterTool(_ sender: Any?) { choose(.highlighter) }
    @objc func selectEraserTool(_ sender: Any?) { choose(.eraser) }
    @objc func selectShapesTool(_ sender: Any?) { choose(.shape) }
    @objc func selectTextTool(_ sender: Any?) { choose(.text) }
    @objc func selectSelectTool(_ sender: Any?) { choose(.select) }
    @objc func selectLaserTool(_ sender: Any?) { choose(.laser) }
    @objc func insertLatex(_ sender: Any?) { choose(.latex) }

    @objc func selectRulerTool(_ sender: Any?) {
        state.rulerOn.toggle()
    }

    /// A menu pick selects the tool outright: it never toggles a popover the way a bar click does.
    private func choose(_ tool: EditorTool) {
        state.tool = tool
        state.toolPopoverOpen = false
    }

    /// The page chip and the page menu both land here.
    func goToPage(_ index: Int) {
        canvasViewController.reveal(page: index)
        focusCanvas()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let action = menuItem.action else { return false }
        switch action {
        case #selector(toggleEditorBar(_:)):
            menuItem.title = state.barHidden ? "Show Toolbar" : "Hide Toolbar"
            return true
        case #selector(selectPenTool(_:)): return mark(menuItem, state.tool == .pen)
        case #selector(selectHighlighterTool(_:)): return mark(menuItem, state.tool == .highlighter)
        case #selector(selectEraserTool(_:)): return mark(menuItem, state.tool == .eraser)
        case #selector(selectShapesTool(_:)): return mark(menuItem, state.tool == .shape)
        case #selector(selectTextTool(_:)): return mark(menuItem, state.tool == .text)
        case #selector(selectSelectTool(_:)): return mark(menuItem, state.tool == .select)
        case #selector(selectLaserTool(_:)): return mark(menuItem, state.tool == .laser)
        case #selector(insertLatex(_:)): return mark(menuItem, state.tool == .latex)
        case #selector(selectRulerTool(_:)): return mark(menuItem, state.rulerOn)
        default:
            return false
        }
    }

    private func mark(_ item: NSMenuItem, _ on: Bool) -> Bool {
        item.state = on ? .on : .off
        return true
    }

    /// Shows a tool's options popover as the second click on its button would. Screenshot runs
    /// use it (`-kallioOpenPopover pen`).
    func openToolPopover(_ tool: EditorTool) {
        guard EditorTool.popoverTools.contains(tool) else { return }
        state.tool = tool
        state.toolPopoverOpen = true
    }

    // MARK: - Document

    /// Shows the notebook's current model from the top: on attach, and after a revert.
    func reloadNotebook() {
        if let notebook {
            canvasViewController.load(notebook)
        } else {
            canvasViewController.unload()
        }
    }

    // MARK: - Drag and drop

    /// Only a notebook or a PDF is accepted; anything else refuses the drop.
    private func dropOperation(for info: NSDraggingInfo) -> NSDragOperation {
        let urls = Self.fileURLs(from: info)
        guard !urls.isEmpty, urls.allSatisfy(Self.isNotebookOrPDF) else { return [] }
        return .copy
    }

    private func performDrop(_ info: NSDraggingInfo) -> Bool {
        guard dropOperation(for: info) != [] else { return false }
        for url in Self.fileURLs(from: info) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        }
        return true
    }

    private static func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objects = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)
        return objects as? [URL] ?? []
    }

    private static func isNotebookOrPDF(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["kallio", "xopp", "xoj", "pdf"].contains(ext)
    }
}

extension EditorTool {
    /// The tools whose second click opens an options popover. Text has none yet.
    static let popoverTools: Set<EditorTool> = [.pen, .highlighter, .eraser, .shape, .select]
}

/// The editor's root view: it accepts file drops and forwards them to the controller.
private final class DropView: NSView {
    var onDragIn: ((NSDraggingInfo) -> NSDragOperation)?
    var onDrop: ((NSDraggingInfo) -> Bool)?

    init() {
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragIn?(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragIn?(sender) ?? []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender) ?? false
    }
}

/// A view that paints itself with a dynamic colour, so it follows light and dark.
class ColorFillView: NSView {
    var fillColor: NSColor {
        didSet { needsDisplay = true }
    }

    init(fillColor: NSColor) {
        self.fillColor = fillColor
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // A dynamic colour only resolves against the appearance that is current while
        // drawing, so the layer gets the light or dark value, not the launch-time one.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fillColor.cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// UI_SPEC colours. Light value first, dark value second.
enum Palette {
    static let bar = color(light: 0xF7F8FA, dark: 0x1F2430)
    static let line = color(light: 0xDFE3EA, dark: 0x343B4C)
    static let canvasDesk = color(light: 0xD5D8E0, dark: 0x141821)
    static let ink = color(light: 0x1B1F2A, dark: 0xF4F6FB)
    static let muted = color(light: 0x4F566A, dark: 0xC5CADA)

    static func color(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return srgb(isDark ? dark : light)
        }
    }

    private static func srgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
