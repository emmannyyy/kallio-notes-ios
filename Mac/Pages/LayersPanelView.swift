import AppKit
import KallioEditor
import XoppCore

/// One layer row: the layer's name, then Hide/Show, Rename, Up, Down and Delete (PAG-11–PAG-16).
private final class LayerRowView: NSView, NSTextFieldDelegate {
    static let height: CGFloat = 28
    static let chipWidth: CGFloat = 42

    var onSelect: (() -> Void)?
    var onToggle: (() -> Void)?
    var onRename: (() -> Void)?
    var onUp: (() -> Void)?
    var onDown: (() -> Void)?
    var onDelete: (() -> Void)?
    var onCommitRename: ((String) -> Void)?

    private let nameButton = NSButton()
    private let renameField = NSTextField(string: "")
    private let toggleChip: NSButton
    private let renameChip: NSButton
    private let upChip: NSButton
    private let downChip: NSButton
    private let deleteChip: NSButton
    private let editing: Bool
    private let editable: Bool
    private var chips: [NSButton] {
        [toggleChip, renameChip, upChip, downChip, deleteChip]
    }

    init(index: Int, layer model: Layer, active: Bool, count: Int, editing: Bool, draft: String, editable: Bool) {
        self.editing = editing
        self.editable = editable
        let number = index + 1
        let name = model.name ?? "Layer \(number)"
        toggleChip = Self.chip(model.visible ? "Hide" : "Show", label: model.visible ? "Hide layer \(number)" : "Show layer \(number)", enabled: editable)
        renameChip = Self.chip("Rename", label: "Rename layer \(number)", enabled: editable)
        upChip = Self.chip("Up", label: "Move layer \(number) up", enabled: editable && index < count - 1)
        downChip = Self.chip("Down", label: "Move layer \(number) down", enabled: editable && index > 0)
        deleteChip = Self.chip("Delete", label: "Delete layer \(number)", enabled: editable && count > 1)
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = NoAnimation.actions
        layer?.cornerRadius = 5
        if active {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.backgroundColor = Palette.accent.withAlphaComponent(0.18).cgColor
            }
        }
        setAccessibilityIdentifier("layer-row-\(number)")
        if editing {
            renameField.stringValue = draft
            renameField.font = .systemFont(ofSize: 12)
            renameField.focusRingType = .none
            renameField.delegate = self
            renameField.setAccessibilityLabel("Layer name")
            addSubview(renameField)
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.renameField.window else { return }
                window.makeFirstResponder(self.renameField)
            }
        } else {
            nameButton.title = name
            nameButton.bezelStyle = .inline
            nameButton.isBordered = false
            nameButton.alignment = .left
            nameButton.font = .systemFont(ofSize: 12, weight: active ? .semibold : .regular)
            nameButton.contentTintColor = editable ? Palette.ink : Palette.muted
            nameButton.isEnabled = editable
            nameButton.lineBreakMode = .byTruncatingTail
            nameButton.target = self
            nameButton.action = #selector(selected)
            nameButton.toolTip = name
            nameButton.setAccessibilityLabel(name)
            nameButton.setAccessibilityIdentifier("layer-name-\(number)")
            addSubview(nameButton)
        }
        for chip in chips {
            chip.target = self
            addSubview(chip)
        }
        toggleChip.action = #selector(toggled)
        renameChip.action = #selector(renameTapped)
        upChip.action = #selector(up)
        downChip.action = #selector(down)
        deleteChip.action = #selector(deleteTapped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func chip(_ title: String, label: String, enabled: Bool) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = .systemFont(ofSize: 10, weight: .medium)
        button.controlSize = .mini
        button.contentTintColor = Palette.accent
        button.isEnabled = enabled
        button.setAccessibilityLabel(label)
        return button
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let chipsWidth = CGFloat(chips.count) * Self.chipWidth
        let nameWidth = max(50, bounds.width - chipsWidth - 6)
        if editing {
            renameField.frame = NSRect(x: 2, y: 3, width: nameWidth - 2, height: max(20, bounds.height - 6))
        } else {
            nameButton.frame = NSRect(x: 4, y: 2, width: nameWidth - 4, height: max(20, bounds.height - 4))
        }
        var x = nameWidth + 4
        for chip in chips {
            chip.sizeToFit()
            chip.frame = NSRect(
                x: x,
                y: ((bounds.height - chip.frame.height) / 2).rounded(),
                width: Self.chipWidth - 2,
                height: chip.frame.height
            )
            x += Self.chipWidth
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard editable else { return }
        onSelect?()
    }

    @objc private func selected() {
        onSelect?()
    }

    @objc private func toggled() {
        onToggle?()
    }

    @objc private func renameTapped() {
        onRename?()
    }

    @objc private func up() {
        onUp?()
    }

    @objc private func down() {
        onDown?()
    }

    @objc private func deleteTapped() {
        onDelete?()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard editing else { return }
        onCommitRename?(renameField.stringValue)
    }

    func textFieldShouldReturn(_ textField: NSTextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

/// The Layers panel (PAG-11–PAG-16): top layer first, the active row filled, and Hide, Rename,
/// Up, Down and Delete for each. It shows one page: every button passes the page the panel last
/// showed, not whatever page happens to be centred now.
final class LayersPanelView: NSView {
    /// The page `show` last laid out.
    private(set) var pageIndex = 0
    var onAdd: ((Int) -> Void)?
    var onSelect: ((Int, Int) -> Void)?
    var onRename: ((Int, Int, String) -> Void)?
    var onToggle: ((Int, Int) -> Void)?
    var onMove: ((Int, Int, Int) -> Void)?
    var onAskDelete: ((Int, Int) -> Void)?

    private let title = NSTextField(labelWithString: "Layers")
    private let addButton = NSButton(title: "Add layer", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let rowsView = FlippedView()
    private var rows: [LayerRowView] = []
    private var page: Page?
    private var editable = true
    private var renaming: Int?
    private var draft = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("layer-panel")
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = Palette.ink
        addSubview(title)
        addButton.bezelStyle = .rounded
        addButton.controlSize = .small
        addButton.font = .systemFont(ofSize: 11, weight: .semibold)
        addButton.target = self
        addButton.action = #selector(addTapped)
        addButton.setAccessibilityLabel("Add layer")
        addButton.setAccessibilityIdentifier("layer-add")
        addSubview(addButton)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = rowsView
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// `editable` is false for a read-only notebook or a damaged page: every control is dimmed.
    func show(page: Page, index: Int, editable: Bool) {
        pageIndex = index
        self.page = page
        self.editable = editable
        title.stringValue = "Layers — Page \(index + 1)"
        addButton.isEnabled = editable
        rows.forEach { $0.removeFromSuperview() }
        rows.removeAll()
        let count = page.layers.count
        let active = Self.activeIndex(page)
        for layerIndex in stride(from: count - 1, through: 0, by: -1) {
            let row = makeRow(
                index: layerIndex,
                layer: page.layers[layerIndex],
                active: layerIndex == active,
                count: count
            )
            rows.append(row)
            rowsView.addSubview(row)
        }
        needsLayout = true
    }

    private func makeRow(index: Int, layer: Layer, active: Bool, count: Int) -> LayerRowView {
        let row = LayerRowView(
            index: index,
            layer: layer,
            active: active,
            count: count,
            editing: renaming == index,
            draft: draft,
            editable: editable
        )
        row.onSelect = { [weak self] in self?.select(index) }
        row.onToggle = { [weak self] in
            guard let self else { return }
            self.onToggle?(self.pageIndex, index)
        }
        row.onRename = { [weak self] in self?.beginRename(index) }
        row.onUp = { [weak self] in
            guard let self else { return }
            self.onMove?(self.pageIndex, index, index + 1)
        }
        row.onDown = { [weak self] in
            guard let self else { return }
            self.onMove?(self.pageIndex, index, index - 1)
        }
        row.onDelete = { [weak self] in
            guard let self else { return }
            self.onAskDelete?(self.pageIndex, index)
        }
        row.onCommitRename = { [weak self] name in self?.commitRename(index, name) }
        return row
    }

    private func select(_ index: Int) {
        guard editable, let page, page.layers.indices.contains(index) else { return }
        onSelect?(pageIndex, index)
    }

    private func beginRename(_ index: Int) {
        guard let page, page.layers.indices.contains(index) else { return }
        draft = page.layers[index].name ?? ""
        renaming = index
        reload()
    }

    private func commitRename(_ index: Int, _ name: String) {
        guard renaming == index else { return }
        renaming = nil
        draft = ""
        onRename?(pageIndex, index, name)
        reload()
    }

    /// Redraws from the page the panel holds, e.g. after a toggle or a rename.
    func reload() {
        guard let page else { return }
        show(page: page, index: pageIndex, editable: editable)
    }

    @objc private func addTapped() {
        onAdd?(pageIndex)
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        title.frame = NSRect(x: 12, y: 8, width: max(0, width - 24), height: 16)
        addButton.sizeToFit()
        addButton.frame = NSRect(
            x: 10,
            y: title.frame.maxY + 8,
            width: max(60, width - 20),
            height: max(24, addButton.frame.height)
        )
        let top = addButton.frame.maxY + 8
        scroll.frame = NSRect(x: 0, y: top, width: width, height: max(0, bounds.height - top - 6))
        let rowWidth = max(1, scroll.contentSize.width)
        var y: CGFloat = 2
        for row in rows {
            row.frame = NSRect(x: 4, y: y, width: max(1, rowWidth - 8), height: LayerRowView.height)
            y += LayerRowView.height + 4
        }
        rowsView.frame = NSRect(x: 0, y: 0, width: rowWidth, height: max(y, scroll.contentSize.height))
    }

    /// The chosen layer, else the top one that is not "Tape".
    static func activeIndex(_ page: Page) -> Int {
        let fallback = unchosenLayerIndex(page)
        guard let chosen = page.activeLayer, page.layers.indices.contains(chosen) else { return fallback }
        return chosen
    }
}
