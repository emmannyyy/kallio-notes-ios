import UIKit
import XoppCore

/// One row. Its height and the width of every slot stay the same when the tool changes.
/// The options pill floats over the page.
final class EditorToolbar: UIView {
    static let barHeight: CGFloat = 56
    static let widePresets: CGFloat = 1024
    static let wideShareLabel: CGFloat = 1280
    /// Below this the cloud chip collapses to its icon (UI_SPEC §5).
    static let wideCloudLabel: CGFloat = 1100
    /// Tried in order until the row fits; the last one is used regardless.
    /// Slot sizes tried in order; below the last one, controls fold into More tools (`foldSteps`).
    private static let compactSlots: [CGFloat] = [44, 40, 38, 36]

    var onTool: ((CanvasTool) -> Void)?
    var onSelectMode: ((Bool) -> Void)?
    var selectLasso = false
    var onWidth: ((Double) -> Void)?
    var onColor: ((Rgba) -> Void)?
    var onStyle: ((LineStyle) -> Void)?
    var onEraserMode: ((EraserMode) -> Void)?
    var onEraserHighlighterOnly: ((Bool) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onPenType: ((PenType) -> Void)?
    var onStabilizer: ((StabilizerLevel) -> Void)?
    var onFingerDrawsMenu: ((Bool) -> Void)?
    var onLatency: ((Bool) -> Void)?
    var onExport: (() -> Void)?
    var onFind: (() -> Void)?
    var onShare: (() -> Void)?
    var onShareAction: ((ShareAction) -> Void)?
    var hasPdfProvider: (() -> Bool)?
    var onShareMenuChanged: ((Bool) -> Void)?
    var onPrint: (() -> Void)?
    var onLibrary: (() -> Void)?
    var onHide: (() -> Void)?
    var onRuler: ((Bool) -> Void)?
    var onPage: ((Int) -> Void)?
    var onZoomOut: (() -> Void)?
    var onZoomIn: (() -> Void)?
    var onFit: (() -> Void)?
    var onFitContent: (() -> Void)?
    var onTextFont: ((String) -> Void)?
    var onTextSize: ((Double) -> Void)?
    var onTextColor: ((Rgba) -> Void)?
    var onSelectColor: ((Rgba) -> Void)?
    var onSelectWidth: ((Double) -> Void)?
    var onKeepWidth: ((Bool) -> Void)?
    var selectKeepWidth = false
    var onFormula: (() -> Void)?
    private(set) var textFont = TextFonts.default
    private(set) var textSize = TextFonts.defaultSize
    private(set) var textColor = black

    let tools = ToolButtons()
    let presets = PenPresetsBar()
    let pill = OptionsPill()
    let popover = ToolPopover()
    let sharePopover = ShareMenuPopover()
    let morePopover = MoreToolsPopover()
    let pages = PageJumpField()
    let zoom = ZoomControls()
    private let documents = UIButton(type: .system)
    private let pagesButton = UIButton(type: .system)
    private let fileButton = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)
    private let undoButton = UIButton(type: .system)
    private let redoButton = UIButton(type: .system)
    /// Whiteboard only (web #30): takes the page-jump field's place.
    private let fitContentButton = UIButton(type: .system)
    private var whiteboard = false
    private let cloudButton = UIButton(type: .system)
    private var cloudLabel = "Save to cloud"
    private var cloudTappable = true
    var onCloud: (() -> Void)?
    private let shareButton = UIButton(type: .system)
    /// FND-04: right zone, left of Share; folds away first (Find stays in File → Find…).
    private let findButton = UIButton(type: .system)
    private var shareBusy = false
    private var penType = defaultPenType
    private var stabilizer: StabilizerLevel = .light
    private var fingerDraws = false
    private var showLatency = false
    private var eraserMode: EraserMode = .stroke
    private(set) var eraserHighlighterOnly = false
    private var rulerOn = false
    private var optionsOpen = false
    private var shapeKind: ShapeKind = .arrow
    private var highlightShape: HighlightShape = .free
    var onShape: ((ShapeKind) -> Void)?
    /// SHP-08 / PEN-06: shape fill on/off and its opacity (10–255), saved as `xournal-shape-fill` ("on:64").
    private var fillOn = false
    private var fillAlpha = 64
    /// The fill for new closed shapes: `-1` when Fill is off.
    var shapeFill: Int { fillOn ? fillAlpha : -1 }
    var onShapeFill: ((Int) -> Void)?
    var onHighlightShape: ((HighlightShape) -> Void)?
    var onEndEditing: (() -> Void)?
    var onChromeChanged: (() -> Void)?
    private var penPresets = defaultPenPresets
    private var highlighterPresets = defaultHighlighterPresets
    private var shownColor = Rgba(r: 0x33, g: 0x33, b: 0xcc)
    private var shownWidth = 0.85
    private var shownStyle: LineStyle = .solid

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.bar
        clipsToBounds = false
        loadPresets()
        icon(documents, ToolbarIcon.documents, "Documents", "toolbar-documents")
        icon(pagesButton, ToolbarIcon.pages, "Pages", "toolbar-pages")
        icon(fileButton, ToolbarIcon.file, "File", "tool-options")
        fileButton.showsMenuAsPrimaryAction = true
        icon(moreButton, ToolbarIcon.more, "More tools", "more-tools")
        icon(undoButton, ToolbarIcon.undo, "Undo", "undo")
        icon(redoButton, ToolbarIcon.redo, "Redo", "redo")
        icon(fitContentButton, ToolbarIcon.fitContent, "Fit to content", "fit-to-content")
        fitContentButton.isHidden = true
        icon(shareButton, ToolbarIcon.share, "Share", "toolbar-share")
        shareButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        shareButton.setTitleColor(BarChrome.ink, for: .normal)
        documents.addTarget(self, action: #selector(documentsTapped), for: .touchUpInside)
        moreButton.addTarget(self, action: #selector(moreTapped), for: .touchUpInside)
        undoButton.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)
        redoButton.addTarget(self, action: #selector(redoTapped), for: .touchUpInside)
        fitContentButton.addTarget(self, action: #selector(fitContentTapped), for: .touchUpInside)
        configureCloudButton()
        shareButton.addTarget(self, action: #selector(shareTapped), for: .touchUpInside)
        icon(findButton, ToolbarIcon.search, "Find", "toolbar-find")
        findButton.addTarget(self, action: #selector(findTapped), for: .touchUpInside)
        undoButton.isEnabled = false
        redoButton.isEnabled = false
        for view in [documents, pagesButton, fileButton, tools, moreButton, presets, undoButton, redoButton, pages, fitContentButton, zoom, cloudButton, findButton, shareButton] {
            addSubview(view)
        }
        addSubview(pill)
        addSubview(popover)
        addSubview(sharePopover)
        sharePopover.onSelect = { [weak self] action in
            self?.closeShareMenu()
            self?.onShareAction?(action)
        }
        addSubview(morePopover)
        wirePopover()
        loadShapePrefs()
        tools.onTool = { [weak self] tool in self?.select(tool) }
        morePopover.onRuler = { [weak self] in self?.rulerTapped() }
        morePopover.onLatex = { [weak self] in
            self?.morePopover.isHidden = true
            self?.onFormula?()
        }
        morePopover.onTool = { [weak self] tool in
            guard let self else { return }
            self.morePopover.isHidden = true
            // A tool folded in here (#82) toggles its options on a second tap, as on the bar.
            if tool != self.tools.tool || self.fold.tools.contains(tool) {
                self.select(tool)
            }
        }
        presets.onColor = { [weak self] color in
            self?.onColor?(color)
            self?.refreshPopover()
        }
        presets.onSize = { [weak self] size in
            self?.onWidth?(size)
            self?.refreshPopover()
        }
        presets.onChange = { [weak self] next in self?.store(next) }
        popover.onColor = { [weak self] color in
            self?.onColor?(color)
            self?.refreshPopover()
        }
        popover.onEndEditing = { [weak self] in self?.onEndEditing?() }
        pill.onEraserMode = { [weak self] mode in
            self?.eraserMode = mode
            self?.pill.showEraser(mode: mode, highlighterOnly: self?.eraserHighlighterOnly ?? false)
            self?.onEraserMode?(mode)
        }
        pill.onEraserHighlighterOnly = { [weak self] on in
            self?.onEraserHighlighterOnly?(on)
        }
        pill.onSelectMode = { [weak self] lasso in
            self?.selectLasso = lasso
            self?.pill.showSelect(lasso: lasso, keepWidth: self?.selectKeepWidth ?? false)
            self?.onSelectMode?(lasso)
        }
        pill.onTextFont = { [weak self] font in
            self?.textFont = font
            self?.onTextFont?(font)
        }
        pill.onTextSize = { [weak self] size in
            self?.textSize = size
            self?.onTextSize?(size)
        }
        pill.onTextColor = { [weak self] color in
            self?.textColor = color
            self?.onTextColor?(color)
        }
        pill.onSelectColor = { [weak self] color in self?.onSelectColor?(color) }
        pill.onSelectWidth = { [weak self] width in self?.onSelectWidth?(width) }
        pill.onKeepWidth = { [weak self] on in
            guard let self else { return }
            self.selectKeepWidth = on
            self.pill.showSelect(lasso: self.selectLasso, keepWidth: on)
            self.onKeepWidth?(on)
        }
        pill.onFormula = { [weak self] in self?.onFormula?() }
        pill.onEndEditing = { [weak self] in self?.onEndEditing?() }
        pages.onGo = { [weak self] index in self?.onPage?(index) }
        pages.onEndEditing = { [weak self] in self?.onEndEditing?() }
        presets.onEndEditing = { [weak self] in self?.onEndEditing?() }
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
        refreshPopover()
    }

    /// ERS-04 toggle state, shown in the Eraser options pill.
    func setEraserHighlighterOnly(_ on: Bool) {
        eraserHighlighterOnly = on
        if !pill.isHidden, pill.accessibilityLabel == "Eraser options" {
            pill.showEraser(mode: eraserMode, highlighterOnly: on)
        }
    }

    func reflect(tool: CanvasTool, mode: EraserMode) {
        eraserMode = mode
        tools.reflect(tool)
        morePopover.reflect(tool: tool)
        morePopover.isHidden = true
        reflectMoreButton(tool)
        applyPresetView(for: tool)
        if tool == .eraser {
            popover.isHidden = true
            parkPresets()
            if optionsOpen {
                pill.showEraser(mode: mode)
            } else {
                pill.hide()
            }
        } else if tool == .select {
            optionsOpen = true
            popover.isHidden = true
            parkPresets()
            pill.showSelect(lasso: selectLasso, keepWidth: selectKeepWidth)
        } else if tool == .text {
            optionsOpen = true
            popover.isHidden = true
            parkPresets()
            pill.showText(font: textFont, size: textSize, color: textColor)
        } else if tool == .latex {
            optionsOpen = true
            popover.isHidden = true
            parkPresets()
            pill.showNote("Tap the page to place a formula.")
        } else {
            optionsOpen = false
            popover.isHidden = true
            pill.hide()
            parkPresets()
        }
        setNeedsLayout()
    }

    func setPage(page: Int, count: Int) {
        pages.show(page: page, count: count)
    }

    func setZoomPercent(_ percent: Int) {
        zoom.setLabel("\(percent)%")
    }

    /// A whiteboard has no pages: no page sidebar button or page jump; Fit to content instead.
    func setWhiteboard(_ on: Bool) {
        whiteboard = on
        pagesButton.isHidden = on
        pages.isHidden = on
        fitContentButton.isHidden = !on
        zoom.setWhiteboard(on)
        rebuildMenu()
        setNeedsLayout()
    }

    var shareAnchor: UIView { shareButton }
    var isShareMenuOpen: Bool { !sharePopover.isHidden }

    func setShareBusy(_ busy: Bool) {
        shareBusy = busy
        sharePopover.update(hasPdf: hasPdfProvider?() ?? false, busy: busy)
    }

    func closeShareMenu() {
        guard !sharePopover.isHidden else { return }
        sharePopover.isHidden = true
        BarChrome.chip(shareButton, on: false)
        onShareMenuChanged?(false)
    }

    /// Inline favourites show for Pen and Highlighter only (UI_SPEC §5). Other tools keep the
    /// space empty so the row never shifts.
    private var inkToolActive: Bool { tools.tool == .pen || tools.tool == .highlighter }

    /// #82: what folds into More tools when one row at the smallest slot is still too wide.
    /// Each step folds a little more, least used first: Find (it stays in the File menu),
    /// Undo/Redo (two- and three-finger taps still work), Select, Text, Shapes, the cloud chip,
    /// the page jump, Eraser, Highlighter.
    private struct Fold: Equatable {
        var find = false
        var history = false
        var tools: Set<CanvasTool> = []
        var cloud = false
        var page = false
    }

    private static let foldSteps: [Fold] = {
        var steps: [Fold] = [Fold()]
        var fold = Fold()
        fold.find = true
        steps.append(fold)
        fold.history = true
        steps.append(fold)
        for tool in [CanvasTool.select, .text, .shape] {
            fold.tools.insert(tool)
            steps.append(fold)
        }
        fold.cloud = true
        steps.append(fold)
        fold.page = true
        steps.append(fold)
        for tool in [CanvasTool.eraser, .highlighter] {
            fold.tools.insert(tool)
            steps.append(fold)
        }
        return steps
    }()

    private var fold = Fold()

    /// The bar's leading/trailing room, plus the iPadOS 26 window controls (traffic lights) when
    /// the window is resizable and they sit over this row.
    private var rowInsets: (leading: CGFloat, trailing: CGFloat) {
        if #available(iOS 26.0, *) {
            let insets = edgeInsets(for: .safeArea(cornerAdaptation: .horizontal))
            return (max(0, insets.left), max(0, insets.right))
        }
        return (safeAreaInsets.left, safeAreaInsets.right)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    /// Debug/UI tests: how many steps folded (0 = everything on the bar).
    private(set) var foldLevel = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        let wide = bounds.width >= Self.widePresets
        let showShareWord = bounds.width >= Self.wideShareLabel
        let cloudWord = bounds.width >= Self.wideCloudLabel
        let margin: CGFloat = wide ? 8 : 4
        let gap: CGFloat = wide ? 4 : 2
        let undoGap: CGFloat = wide ? 8 : 2
        let shareWidthFull: CGFloat = showShareWord ? 92 : 44
        let presetsWidth: CGFloat = wide ? 196 : 0
        if cloudWord {
            // Measure the chip with its words on (they were off after a narrow layout or at launch).
            setCloudWord(true)
        }
        let cloudFull = cloudWord ? min(150, cloudButton.intrinsicContentSize.width + 8) : 0
        let insets = rowInsets
        let leading = margin + insets.leading
        let trailing = margin + insets.trailing
        // UI_SPEC §5, one row in three zones:
        //   left   Documents, Pages, File
        //   centre six tools, More, favourites (Pen/Highlighter), Undo, Redo
        //   right  Cloud, page jump (or Fit to content), Zoom %, Share
        // Narrow widths narrow the buttons, then fold controls into More tools (#82): every
        // control stays reachable and nothing overlaps.
        func fits(slot s: CGFloat, fold: Fold) -> Bool {
            let leftCount: CGFloat = whiteboard ? 2 : 3
            let leftEnd = leading + leftCount * (s + gap)
            let pageWidth: CGFloat = whiteboard ? s : (wide ? 88 : 74)
            let zoomWidth: CGFloat = wide ? 64 : 56
            let shareWidth = showShareWord ? shareWidthFull : s
            let cloudWidth = cloudWord ? cloudFull : s
            var right = shareWidth + gap + zoomWidth + undoGap
            if !(fold.page && !whiteboard) { right += pageWidth + gap }
            if !fold.cloud { right += cloudWidth + gap }
            if !fold.find { right += 44 + gap }
            let visibleTools = CGFloat(tools.toolCount - fold.tools.count)
            var cluster = visibleTools * (s + 2) - 2 + 2 + s + (wide ? 4 + presetsWidth : 0)
            if !fold.history { cluster += undoGap + s + 2 + s }
            return leftEnd + cluster <= bounds.width - trailing - right
        }
        var choice: (slot: CGFloat, fold: Fold, level: Int)?
        for slot in Self.compactSlots where fits(slot: slot, fold: Fold()) {
            choice = (slot, Fold(), 0)
            break
        }
        if choice == nil {
            let smallest = Self.compactSlots[Self.compactSlots.count - 1]
            let level = Self.foldSteps.indices.dropFirst().first { fits(slot: smallest, fold: Self.foldSteps[$0]) }
                ?? Self.foldSteps.count - 1
            choice = (smallest, Self.foldSteps[level], level)
        }
        let slot = choice?.slot ?? 36
        applyFold(choice?.fold ?? Fold())
        foldLevel = choice?.level ?? 0
        tools.slotSize = slot
        let y = (bounds.height - 44) / 2
        var x: CGFloat = leading
        func place(_ view: UIView, _ width: CGFloat, gap: CGFloat = gap) {
            view.frame = CGRect(x: x, y: y, width: width, height: 44)
            x += width + gap
        }
        place(documents, slot)
        if !whiteboard {
            place(pagesButton, slot)
        }
        place(fileButton, slot)
        let leftEnd = x

        shareButton.setTitle(showShareWord ? " Share" : nil, for: .normal)
        let shareWidth: CGFloat = showShareWord ? shareWidthFull : slot
        shareButton.frame = CGRect(x: bounds.width - trailing - shareWidth, y: y, width: shareWidth, height: 44)
        var edge = shareButton.frame.minX
        findButton.isHidden = fold.find
        if !fold.find {
            findButton.frame = CGRect(x: edge - gap - 44, y: y, width: 44, height: 44)
            edge = findButton.frame.minX
        }
        let zoomWidth: CGFloat = wide ? 64 : 56
        zoom.frame = CGRect(x: edge - gap - zoomWidth, y: y, width: zoomWidth, height: 44)
        edge = zoom.frame.minX
        let pagesWidth: CGFloat = wide ? 88 : 74
        if whiteboard || !fold.page {
            let pageSlot = whiteboard ? fitContentButton : pages
            pageSlot.frame = CGRect(
                x: edge - gap - (whiteboard ? slot : pagesWidth),
                y: y,
                width: whiteboard ? slot : pagesWidth,
                height: 44
            )
            edge = pageSlot.frame.minX
        }
        if fold.cloud {
            // In the More tools list the chip reads as a row: icon and its words.
            setCloudWord(true)
        } else {
            setCloudWord(cloudWord)
            let cloudWidth = cloudWord ? cloudFull : slot
            cloudButton.frame = CGRect(x: edge - gap - cloudWidth, y: y, width: cloudWidth, height: 44)
            edge = cloudButton.frame.minX
        }
        let rightStart = edge - undoGap

        let toolWidth = tools.intrinsicContentSize.width
        let historyWidth = fold.history ? 0 : undoGap + slot + 2 + slot
        let cluster = toolWidth + 2 + slot + (wide ? 4 + presetsWidth : 0) + historyWidth
        let free = max(0, rightStart - leftEnd)
        x = leftEnd + max(0, (free - cluster) / 2)
        tools.frame = CGRect(x: x, y: y, width: toolWidth, height: 44)
        x += toolWidth + 2
        moreButton.frame = CGRect(x: x, y: y, width: slot, height: 44)
        x += slot + (wide ? 4 : 0)
        if popover.isHidden, wide {
            popover.detachPresets()
            if presets.superview !== self {
                presets.removeFromSuperview()
                insertSubview(presets, belowSubview: pill)
            }
            presets.isHidden = !inkToolActive
            presets.setInline(true)
            presets.frame = CGRect(x: x, y: y, width: presetsWidth, height: 44)
        } else if popover.isHidden {
            popover.detachPresets()
            presets.isHidden = true
        }
        x += presetsWidth + undoGap
        if !fold.history {
            undoButton.frame = CGRect(x: x, y: y, width: slot, height: 44)
            redoButton.frame = CGRect(x: undoButton.frame.maxX + 2, y: y, width: slot, height: 44)
        }

        // A tool folded into More tools anchors its options at the More button.
        let anchorButton: UIView? = tools.button(for: tools.tool) ?? (fold.tools.contains(tools.tool) ? moreButton : nil)
        let anchor = anchorButton.map { $0.convert($0.bounds, to: self) } ?? tools.frame
        let pillSize = pill.fittingSize(maxWidth: bounds.width - 16)
        var pillX = anchor.minX
        pillX = min(max(8, pillX), max(8, bounds.width - 8 - pillSize.width))
        pill.frame = CGRect(x: pillX, y: bounds.height + 6, width: pillSize.width, height: pillSize.height)
        let popSize = popover.sizeThatFits(bounds.size)
        var popX = anchor.midX - popSize.width / 2
        popX = min(max(8, popX), max(8, bounds.width - 8 - popSize.width))
        popover.frame = CGRect(x: popX, y: bounds.height + 6, width: popSize.width, height: popSize.height)
        if !popover.isHidden, tools.tool != .shape {
            popover.embed(presets)
        }
        let shareSize = sharePopover.sizeThatFits(bounds.size)
        let shareX = min(max(8, shareButton.frame.maxX - shareSize.width), max(8, bounds.width - 8 - shareSize.width))
        sharePopover.frame = CGRect(x: shareX, y: bounds.height + 6, width: shareSize.width, height: shareSize.height)
        let moreSize = morePopover.sizeThatFits(bounds.size)
        var moreX = moreButton.frame.midX - moreSize.width / 2
        moreX = min(max(8, moreX), max(8, bounds.width - 8 - moreSize.width))
        morePopover.frame = CGRect(x: moreX, y: bounds.height + 6, width: moreSize.width, height: moreSize.height)
    }

    /// Moves controls between the bar and the More tools list (#82).
    private func applyFold(_ next: Fold) {
        let effective = Fold(find: next.find, history: next.history, tools: next.tools, cloud: next.cloud, page: next.page && !whiteboard)
        guard effective != fold else { return }
        fold = effective
        tools.folded = effective.tools
        for view in [undoButton, redoButton, cloudButton, pages] where view.superview !== self {
            view.removeFromSuperview()
            insertSubview(view, belowSubview: pill)
        }
        morePopover.setOverflow(
            tools: MoreToolsPopover.foldable.filter { effective.tools.contains($0) },
            history: effective.history ? (undoButton, redoButton) : nil,
            page: effective.page ? pages : nil,
            cloud: effective.cloud ? cloudButton : nil
        )
        reflectMoreButton()
        onChromeChanged?()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return false }
        if bounds.contains(point) { return true }
        if !sharePopover.isHidden, sharePopover.point(inside: sharePopover.convert(point, from: self), with: event) { return true }
        if !pill.isHidden, pill.frame.contains(point) { return true }
        if !popover.isHidden, popover.point(inside: popover.convert(point, from: self), with: event) { return true }
        if !morePopover.isHidden, morePopover.frame.contains(point) { return true }
        if !presets.isHidden, presets.point(inside: presets.convert(point, from: self), with: event) { return true }
        if zoom.point(inside: zoom.convert(point, from: self), with: event) { return true }
        return false
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }
        if !sharePopover.isHidden {
            let local = sharePopover.convert(point, from: self)
            if let hit = sharePopover.hitTest(local, with: event) { return hit }
        }
        if !morePopover.isHidden {
            let local = morePopover.convert(point, from: self)
            if let hit = morePopover.hitTest(local, with: event) { return hit }
        }
        if !popover.isHidden {
            let local = popover.convert(point, from: self)
            if let hit = popover.hitTest(local, with: event) { return hit }
        }
        if !pill.isHidden {
            let local = pill.convert(point, from: self)
            if let hit = pill.hitTest(local, with: event) { return hit }
        }
        if !presets.isHidden {
            let presetPoint = presets.convert(point, from: self)
            if let hit = presets.hitTest(presetPoint, with: event), hit !== presets { return hit }
        }
        let zoomPoint = zoom.convert(point, from: self)
        if let hit = zoom.hitTest(zoomPoint, with: event), hit !== zoom { return hit }
        return super.hitTest(point, with: event)
    }

    private func select(_ tool: CanvasTool) {
        closeShareMenu()
        morePopover.isHidden = true
        if tool == tools.tool {
            toggleOptions(tool)
            return
        }
        optionsOpen = false
        popover.isHidden = true
        pill.hide()
        parkPresets()
        tools.reflect(tool)
        applyPresetView(for: tool)
        onTool?(tool)
    }

    private func toggleOptions(_ tool: CanvasTool) {
        if optionsOpen {
            optionsOpen = false
            popover.isHidden = true
            pill.hide()
            parkPresets()
            setNeedsLayout()
            onChromeChanged?()
            return
        }
        optionsOpen = true
        pill.hide()
        switch tool {
        case .pen:
            popover.showPen()
        case .highlighter:
            popover.showHighlighter()
        case .shape:
            popover.showShapes()
        case .eraser:
            popover.isHidden = true
            parkPresets()
            pill.showEraser(mode: eraserMode, highlighterOnly: eraserHighlighterOnly)
            setNeedsLayout()
            onChromeChanged?()
            return
        case .select:
            popover.isHidden = true
            parkPresets()
            pill.showSelect(lasso: selectLasso, keepWidth: selectKeepWidth)
            setNeedsLayout()
            onChromeChanged?()
            return
        case .text:
            popover.isHidden = true
            parkPresets()
            pill.showText(font: textFont, size: textSize, color: textColor)
            setNeedsLayout()
            onChromeChanged?()
            return
        default:
            optionsOpen = false
            popover.isHidden = true
            onChromeChanged?()
            return
        }
        refreshPopover()
        setNeedsLayout()
        onChromeChanged?()
    }

    /// Closes any open popover, options pill, inline preset editor, More menu, Share menu, or Zoom popover.
    @discardableResult
    func dismissOverlays() -> Bool {
        let hadOpen = !sharePopover.isHidden || !morePopover.isHidden || !popover.isHidden || !pill.isHidden || zoom.isOpen || optionsOpen
        closeShareMenu()
        morePopover.isHidden = true
        optionsOpen = false
        popover.isHidden = true
        pill.hide()
        zoom.close()
        parkPresets()
        if hadOpen {
            setNeedsLayout()
            onChromeChanged?()
        }
        return hadOpen
    }

    private func parkPresets() {
        popover.detachPresets()
        if presets.superview !== self {
            presets.removeFromSuperview()
            insertSubview(presets, belowSubview: pill)
        }
        let wide = bounds.width >= Self.widePresets
        presets.setInline(wide)
        presets.isHidden = !wide || !inkToolActive
        presets.closeEditors()
        setNeedsLayout()
    }

    private func refreshPopover() {
        popover.reflect(
            penType: penType,
            stabilizer: stabilizer,
            color: presets.activeColor,
            size: presets.activeSize,
            style: shownStyle,
            shape: shapeKind,
            highlight: highlightShape,
            fill: shapeFill,
            fillAlpha: fillAlpha
        )
    }

    private func wirePopover() {
        popover.ball.addTarget(self, action: #selector(ballTapped), for: .touchUpInside)
        popover.fountain.addTarget(self, action: #selector(fountainTapped), for: .touchUpInside)
        for index in 0..<LineStyle.allCases.count {
            popover.styleButton(index)?.addTarget(self, action: #selector(styleTapped(_:)), for: .touchUpInside)
        }
        for index in 0..<8 {
            popover.shapeButton(index)?.addTarget(self, action: #selector(shapeTapped(_:)), for: .touchUpInside)
        }
        for index in 0..<3 {
            popover.highlightButton(index)?.addTarget(self, action: #selector(highlightTapped(_:)), for: .touchUpInside)
        }
        popover.fillButton.addTarget(self, action: #selector(fillTapped), for: .touchUpInside)
        popover.fillSlider.addTarget(self, action: #selector(fillSlid), for: .valueChanged)
        stabilizerMenu()
    }

    private func stabilizerMenu() {
        let levels: [StabilizerLevel] = [.off, .light, .strong]
        popover.stabilizer.menu = UIMenu(children: levels.map { level in
            UIAction(title: level.rawValue.prefix(1).uppercased() + level.rawValue.dropFirst(), state: stabilizer == level ? .on : .off) { [weak self] _ in
                self?.stabilizer = level
                self?.refreshPopover()
                self?.rebuildMenu()
                self?.onStabilizer?(level)
            }
        })
    }

    private func loadShapePrefs() {
        let args = LaunchArgs.current
        let keep = args.contains("-xwKeepPrefs")
        if args.contains("-xwUITest"), !keep { return }
        if let raw = UserDefaults.standard.string(forKey: "xournal-shape"), let kind = ShapeKind(rawValue: raw) {
            shapeKind = kind
        }
        if let raw = UserDefaults.standard.string(forKey: "xournal-highlight-shape"), let kind = HighlightShape(rawValue: raw) {
            highlightShape = kind
        }
        if let parsed = Self.parseShapeFill(UserDefaults.standard.string(forKey: Self.shapeFillKey) ?? "") {
            fillOn = parsed.on
            fillAlpha = parsed.alpha
        }
    }

    static let shapeFillKey = "xournal-shape-fill"

    /// `"on:96"` / `"off:64"`, the web's `PREF_SHAPE_FILL` format. The opacity is clamped to 10–255.
    static func parseShapeFill(_ raw: String) -> (on: Bool, alpha: Int)? {
        let parts = raw.split(separator: ":")
        guard parts.count == 2, parts[0] == "on" || parts[0] == "off", let value = Int(parts[1]) else { return nil }
        return (parts[0] == "on", max(10, min(255, value)))
    }

    private func saveShapeFill() {
        UserDefaults.standard.set("\(fillOn ? "on" : "off"):\(fillAlpha)", forKey: Self.shapeFillKey)
    }

    func applyTextStyle(font: String, size: Double, color: Rgba) {
        textFont = font
        textSize = size
        textColor = color
        if tools.tool == .text {
            pill.showText(font: font, size: size, color: color)
        }
    }

    func setInk(color: Rgba, width: Double, style: LineStyle) {
        shownColor = color
        shownWidth = width
        shownStyle = style
        applyPresetView(for: tools.tool)
        refreshPopover()
    }

    func closePresetEditors() {
        presets.closeEditors()
        morePopover.isHidden = true
    }

    func presetSizes(for tool: CanvasTool) -> [Double] {
        tool == .highlighter ? highlighterPresets.sizes : penPresets.sizes
    }

    private func applyPresetView(for tool: CanvasTool) {
        switch tool {
        case .highlighter:
            presets.show(highlighterPresets, range: highlighterWidthRange, color: shownColor, width: shownWidth)
        default:
            presets.show(penPresets, range: penWidthRange, color: shownColor, width: shownWidth)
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
        let args = LaunchArgs.current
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

    var selectedShape: ShapeKind { shapeKind }
    var selectedHighlight: HighlightShape { highlightShape }

    private func placeholder(_ tool: CanvasTool) -> String {
        switch tool {
        case .text: return ""
        case .shape: return "Shapes arrive with the next update."
        default: return ""
        }
    }

    func rebuildMenu() {
        fileButton.menu = FileMenu.menu(
            FileMenu.State(penType: penType, stabilizer: stabilizer, fingerDraws: fingerDraws, showLatency: showLatency),
            onPenType: { [weak self] in self?.onPenType?($0) },
            onStabilizer: { [weak self] in self?.onStabilizer?($0) },
            onFingerDraws: { [weak self] in self?.onFingerDrawsMenu?($0) },
            onLatency: { [weak self] in self?.onLatency?($0) },
            onLibrary: { [weak self] in self?.onLibrary?() },
            onHide: { [weak self] in self?.onHide?() }
        )
    }

    private func icon(_ button: UIButton, _ image: UIImage?, _ label: String, _ identifier: String) {
        button.setImage(image, for: .normal)
        BarChrome.chip(button, on: false)
        button.accessibilityLabel = label
        button.accessibilityIdentifier = identifier
    }

    @objc private func documentsTapped() {
        closeShareMenu()
        onLibrary?()
    }
    @objc private func moreTapped() {
        let opening = morePopover.isHidden
        if opening {
            closeShareMenu()
            optionsOpen = false
            popover.isHidden = true
            pill.hide()
            parkPresets()
            morePopover.reflect(tool: tools.tool)
        }
        morePopover.isHidden = !opening
        setNeedsLayout()
        onChromeChanged?()
    }
    /// The canvas owns the ruler; this keeps the button showing what is really there.
    func reflect(ruler on: Bool) {
        rulerOn = on
        morePopover.reflect(ruler: on)
        reflectMoreButton()
    }

    private func rulerTapped() {
        closeShareMenu()
        morePopover.isHidden = true
        rulerOn.toggle()
        morePopover.reflect(ruler: rulerOn)
        reflectMoreButton()
        onRuler?(rulerOn)
        setNeedsLayout()
        onChromeChanged?()
    }

    /// The More button shows the active tool from inside it (Laser, LaTeX) with the blue chip (UI_SPEC §5).
    private func reflectMoreButton(_ current: CanvasTool? = nil) {
        let tool = current ?? tools.tool
        let inside: CanvasTool? = (tool == .laser || tool == .latex || tool == .read
            || fold.tools.contains(tool)) ? tool : nil
        let image: UIImage
        switch inside {
        case .highlighter: image = ToolbarIcon.highlighter
        case .eraser: image = ToolbarIcon.eraser
        case .shape: image = ToolbarIcon.shapes
        case .text: image = ToolbarIcon.text
        case .select: image = ToolbarIcon.select
        case .laser: image = ToolbarIcon.laser
        case .latex: image = ToolbarIcon.latex
        case .read: image = ToolbarIcon.read
        default: image = ToolbarIcon.more
        }
        moreButton.setImage(image, for: .normal)
        BarChrome.chip(moreButton, on: inside != nil)
        moreButton.accessibilityValue = inside == nil ? nil : "selected"
    }

    private func configureCloudButton() {
        var config = UIButton.Configuration.plain()
        config.image = KallioIcon.cloudUp.image(size: 20)
        config.imagePadding = 6
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 13, weight: .semibold)
            return out
        }
        cloudButton.configuration = config
        cloudButton.accessibilityIdentifier = "cloud-status"
        cloudButton.addTarget(self, action: #selector(cloudTapped), for: .touchUpInside)
        applyCloud()
    }

    /// Cloud status chip (moved here from the tab bar, UI_SPEC §5/§6).
    func setCloud(label: String, title: String, tappable: Bool) {
        cloudLabel = label
        cloudTappable = tappable
        cloudButton.accessibilityLabel = title
        applyCloud()
        setNeedsLayout()
    }

    private func setCloudWord(_ on: Bool) {
        if (cloudButton.configuration?.title != nil) != on {
            cloudButton.configuration?.title = on ? cloudLabel : nil
        }
    }

    private func applyCloud() {
        cloudButton.configuration?.image = (cloudTappable ? KallioIcon.cloudUp : KallioIcon.cloud).image(size: 20)
        if cloudButton.configuration?.title != nil {
            cloudButton.configuration?.title = cloudLabel
        }
        cloudButton.configuration?.baseForegroundColor = cloudTappable ? BarChrome.accent : BarChrome.muted
        cloudButton.isUserInteractionEnabled = cloudTappable
        cloudButton.accessibilityTraits = cloudTappable ? .button : .staticText
        BarChrome.chip(cloudButton, on: false)
    }

    @objc private func cloudTapped() {
        closeShareMenu()
        onCloud?()
    }
    @objc private func ballTapped() {
        penType = .ball
        refreshPopover()
        rebuildMenu()
        onPenType?(.ball)
    }
    @objc private func fountainTapped() {
        penType = .fountain
        refreshPopover()
        rebuildMenu()
        onPenType?(.fountain)
    }
    @objc private func styleTapped(_ sender: UIButton) {
        let styles = LineStyle.allCases
        guard styles.indices.contains(sender.tag) else { return }
        shownStyle = styles[sender.tag]
        refreshPopover()
        onStyle?(shownStyle)
    }
    @objc private func shapeTapped(_ sender: UIButton) {
        guard shapes.indices.contains(sender.tag) else { return }
        shapeKind = shapes[sender.tag].id
        UserDefaults.standard.set(shapeKind.rawValue, forKey: "xournal-shape")
        refreshPopover()
        onShape?(shapeKind)
    }
    @objc private func fillTapped() {
        fillOn.toggle()
        saveShapeFill()
        refreshPopover()
        setNeedsLayout()
        onShapeFill?(shapeFill)
    }

    @objc private func fillSlid() {
        let next = max(10, min(255, Int(popover.fillSlider.value.rounded())))
        guard next != fillAlpha else { return }
        fillAlpha = next
        fillOn = true
        saveShapeFill()
        refreshPopover()
        onShapeFill?(shapeFill)
    }

    @objc private func highlightTapped(_ sender: UIButton) {
        let kinds: [HighlightShape] = [.free, .line, .rect]
        guard kinds.indices.contains(sender.tag) else { return }
        highlightShape = kinds[sender.tag]
        UserDefaults.standard.set(highlightShape.rawValue, forKey: "xournal-highlight-shape")
        refreshPopover()
        setNeedsLayout() // Box hides the line-style row, so the card changes height.
        onHighlightShape?(highlightShape)
    }
    @objc private func undoTapped() { onUndo?() }
    @objc private func redoTapped() { onRedo?() }
    @objc private func findTapped() { onFind?() }

    @objc private func fitContentTapped() {
        closeShareMenu()
        onFitContent?()
    }
    @objc private func shareTapped() {
        if !sharePopover.isHidden {
            closeShareMenu()
            return
        }
        optionsOpen = false
        popover.isHidden = true
        pill.hide()
        parkPresets()
        presets.closeEditors()
        morePopover.isHidden = true
        sharePopover.update(hasPdf: hasPdfProvider?() ?? false, busy: shareBusy)
        sharePopover.isHidden = false
        BarChrome.chip(shareButton, on: true)
        setNeedsLayout()
        onShareMenuChanged?(true)
    }
}
