import UIKit
import XoppCore

/// One row. Its height and the width of every slot stay the same when the tool changes.
/// The options pill floats over the page.
final class EditorToolbar: UIView {
    static let barHeight: CGFloat = 56
    static let widePresets: CGFloat = 1024

    var onTool: ((CanvasTool) -> Void)?
    var onWidth: ((Double) -> Void)?
    var onColor: ((Rgba) -> Void)?
    var onEraserMode: ((EraserMode) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onPenType: ((PenType) -> Void)?
    var onStabilizer: ((StabilizerLevel) -> Void)?
    var onFingerDrawsMenu: ((Bool) -> Void)?
    var onLatency: ((Bool) -> Void)?
    var onExport: (() -> Void)?
    var onShare: (() -> Void)?
    var onPrint: (() -> Void)?
    var onLibrary: (() -> Void)?
    var onHide: (() -> Void)?
    var onRuler: ((Bool) -> Void)?
    var onPage: ((Int) -> Void)?
    var onZoomOut: (() -> Void)?
    var onZoomIn: (() -> Void)?
    var onFit: (() -> Void)?

    let tools = ToolButtons()
    let presets = PenPresetsBar()
    let pill = OptionsPill()
    let pages = PageJumpField()
    let zoom = ZoomControls()
    private let documents = UIButton(type: .system)
    private let fileButton = UIButton(type: .system)
    private let rulerButton = UIButton(type: .system)
    private let undoButton = UIButton(type: .system)
    private let redoButton = UIButton(type: .system)
    private let hideButton = UIButton(type: .system)
    private var penType: PenType = .fountain
    private var stabilizer: StabilizerLevel = .light
    private var fingerDraws = false
    private var showLatency = false
    private var eraserMode: EraserMode = .stroke
    private var rulerOn = false
    private var optionsOpen = false
    private var penPresets = defaultPenPresets
    private var highlighterPresets = defaultHighlighterPresets
    private var penColorIndex = 0
    private var penSizeIndex = 1
    private var highlighterColorIndex = 0
    private var highlighterSizeIndex = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.bar
        clipsToBounds = false
        loadPresets()
        icon(documents, ToolbarIcon.documents, "Documents", "toolbar-documents")
        icon(fileButton, ToolbarIcon.file, "File", "tool-options")
        fileButton.showsMenuAsPrimaryAction = true
        icon(rulerButton, ToolbarIcon.ruler, "Ruler", "tool-ruler")
        icon(undoButton, ToolbarIcon.undo, "Undo", "undo")
        icon(redoButton, ToolbarIcon.redo, "Redo", "redo")
        icon(hideButton, ToolbarIcon.hide, "Hide toolbar", "hide-toolbar")
        documents.addTarget(self, action: #selector(documentsTapped), for: .touchUpInside)
        rulerButton.addTarget(self, action: #selector(rulerTapped), for: .touchUpInside)
        undoButton.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)
        redoButton.addTarget(self, action: #selector(redoTapped), for: .touchUpInside)
        hideButton.addTarget(self, action: #selector(hideTapped), for: .touchUpInside)
        undoButton.isEnabled = false
        redoButton.isEnabled = false
        for view in [documents, fileButton, tools, presets, rulerButton, undoButton, redoButton, pages, zoom, hideButton] {
            addSubview(view)
        }
        addSubview(pill)
        tools.onTool = { [weak self] tool in self?.select(tool) }
        presets.onColor = { [weak self] color in self?.onColor?(color) }
        presets.onSize = { [weak self] size in self?.onWidth?(size) }
        presets.onChange = { [weak self] next in self?.store(next) }
        pill.onEraserMode = { [weak self] mode in
            self?.eraserMode = mode
            self?.pill.showEraser(mode: mode)
            self?.onEraserMode?(mode)
        }
        pages.onGo = { [weak self] index in self?.onPage?(index) }
        zoom.onZoomOut = { [weak self] in self?.onZoomOut?() }
        zoom.onZoomIn = { [weak self] in self?.onZoomIn?() }
        zoom.onFit = { [weak self] in self?.onFit?() }
        rebuildMenu()
        reflect(tool: .pen, mode: .stroke)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setHistory(canUndo: Bool, canRedo: Bool) {
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
    }

    func setOptions(penType: PenType, stabilizer: StabilizerLevel, fingerDraws: Bool, showLatency: Bool = false) {
        self.penType = penType
        self.stabilizer = stabilizer
        self.fingerDraws = fingerDraws
        self.showLatency = showLatency
        rebuildMenu()
    }

    func reflect(tool: CanvasTool, mode: EraserMode) {
        eraserMode = mode
        tools.reflect(tool)
        applyPresetView(for: tool)
        if tool == .eraser {
            optionsOpen = true
            pill.showEraser(mode: mode)
        } else if optionsOpen, tool == .select || tool == .text || tool == .shape {
            pill.showNote(placeholder(tool))
        } else {
            optionsOpen = false
            pill.hide()
        }
    }

    func setPage(page: Int, count: Int) {
        pages.show(page: page, count: count)
    }

    func setZoomPercent(_ percent: Int) {
        zoom.setLabel("\(percent)%")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let wide = bounds.width >= Self.widePresets
        presets.setInline(wide)
        let y = (bounds.height - 44) / 2
        var x: CGFloat = 8
        func place(_ view: UIView, _ width: CGFloat) {
            view.frame = CGRect(x: x, y: y, width: width, height: 44)
            x += width + 2
        }
        place(documents, 44)
        place(fileButton, 44)
        place(tools, tools.intrinsicContentSize.width)
        place(rulerButton, 44)
        if wide {
            if presets.superview !== self { addSubview(presets) }
            place(presets, 200)
        } else {
            presets.frame = CGRect(x: 12, y: 8, width: 262, height: 44)
        }
        place(undoButton, 44)
        place(redoButton, 44)
        let right = bounds.width - 8
        hideButton.frame = CGRect(x: right - 44, y: y, width: 44, height: 44)
        zoom.frame = CGRect(x: hideButton.frame.minX - 70, y: y, width: 64, height: 44)
        pages.frame = CGRect(x: zoom.frame.minX - 78, y: y, width: 74, height: 44)
        if !wide {
            pill.addSubview(presets)
        }
        let anchor = tools.button(for: tools.tool)?.frame ?? tools.frame
        pill.frame = CGRect(x: max(8, anchor.minX), y: bounds.height + 6, width: wide ? 280 : 286, height: wide ? 52 : 108)
        if !wide {
            presets.frame = CGRect(x: 12, y: 52, width: 262, height: 44)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if bounds.contains(point) { return true }
        if !pill.isHidden, pill.frame.contains(point) { return true }
        if presets.point(inside: presets.convert(point, from: self), with: event) { return true }
        if zoom.point(inside: zoom.convert(point, from: self), with: event) { return true }
        return false
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !pill.isHidden {
            let local = pill.convert(point, from: self)
            if let hit = pill.hitTest(local, with: event) { return hit }
        }
        let presetPoint = presets.convert(point, from: self)
        if let hit = presets.hitTest(presetPoint, with: event), hit !== presets { return hit }
        let zoomPoint = zoom.convert(point, from: self)
        if let hit = zoom.hitTest(zoomPoint, with: event), hit !== zoom { return hit }
        return super.hitTest(point, with: event)
    }

    private func select(_ tool: CanvasTool) {
        if tool == tools.tool {
            if tool == .eraser {
                pill.showEraser(mode: eraserMode)
                return
            }
            optionsOpen.toggle()
            if optionsOpen, tool == .select || tool == .text || tool == .shape {
                pill.showNote(placeholder(tool))
            } else if optionsOpen, bounds.width < Self.widePresets {
                pill.whole.isHidden = true
                pill.split.isHidden = true
                pill.note.isHidden = true
                pill.isHidden = false
            } else {
                pill.hide()
                optionsOpen = false
            }
            return
        }
        optionsOpen = tool == .eraser
        tools.reflect(tool)
        applyPresetView(for: tool)
        if tool == .eraser {
            pill.showEraser(mode: eraserMode)
        } else {
            pill.hide()
        }
        onTool?(tool)
    }

    private func applyPresetView(for tool: CanvasTool) {
        switch tool {
        case .highlighter:
            presets.show(highlighterPresets, range: highlighterWidthRange, colorIndex: highlighterColorIndex, sizeIndex: highlighterSizeIndex)
        default:
            presets.show(penPresets, range: penWidthRange, colorIndex: penColorIndex, sizeIndex: penSizeIndex)
        }
    }

    private func store(_ next: ToolPresets) {
        if tools.tool == .highlighter {
            highlighterPresets = next
            write(next, key: prefHighlighterPresets)
        } else {
            penPresets = next
            write(next, key: prefPenPresets)
        }
    }

    private func loadPresets() {
        let args = ProcessInfo.processInfo.arguments
        let keep = args.contains("-xwKeepPrefs")
        if args.contains("-xwUITest"), !keep { return }
        penPresets = storedPresets(UserDefaults.standard.string(forKey: prefPenPresets) ?? "", fallback: defaultPenPresets, range: penWidthRange)
        highlighterPresets = storedPresets(
            UserDefaults.standard.string(forKey: prefHighlighterPresets) ?? "",
            fallback: defaultHighlighterPresets,
            range: highlighterWidthRange
        )
    }

    private func write(_ presets: ToolPresets, key: String) {
        UserDefaults.standard.set(presetsToPref(presets), forKey: key)
    }

    private func placeholder(_ tool: CanvasTool) -> String {
        switch tool {
        case .select: return "Select arrives with the next update."
        case .text: return "Text arrives with the next update."
        case .shape: return "Shapes arrive with the next update."
        default: return ""
        }
    }

    private func rebuildMenu() {
        fileButton.menu = FileMenu.menu(
            FileMenu.State(penType: penType, stabilizer: stabilizer, fingerDraws: fingerDraws, showLatency: showLatency),
            onPenType: { [weak self] in self?.onPenType?($0) },
            onStabilizer: { [weak self] in self?.onStabilizer?($0) },
            onFingerDraws: { [weak self] in self?.onFingerDrawsMenu?($0) },
            onLatency: { [weak self] in self?.onLatency?($0) },
            onExport: { [weak self] in self?.onExport?() },
            onShare: { [weak self] in self?.onShare?() },
            onPrint: { [weak self] in self?.onPrint?() },
            onLibrary: { [weak self] in self?.onLibrary?() },
            onHide: { [weak self] in self?.onHide?() }
        )
    }

    private func icon(_ button: UIButton, _ image: UIImage?, _ label: String, _ identifier: String) {
        button.setImage(image, for: .normal)
        button.tintColor = BarChrome.ink
        button.accessibilityLabel = label
        button.accessibilityIdentifier = identifier
    }

    @objc private func documentsTapped() { onLibrary?() }
    @objc private func rulerTapped() {
        rulerOn.toggle()
        rulerButton.backgroundColor = rulerOn ? BarChrome.pressed : .clear
        rulerButton.accessibilityValue = rulerOn ? "on" : "off"
        onRuler?(rulerOn)
    }
    @objc private func undoTapped() { onUndo?() }
    @objc private func redoTapped() { onRedo?() }
    @objc private func hideTapped() { onHide?() }
}
