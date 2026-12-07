import UIKit
import XoppCore

/// Five colour slots and three size slots. Tap applies. Tap the slot in use, or hold it, to edit.
final class PenPresetsBar: UIView {
    var onColor: ((Rgba) -> Void)?
    var onSize: ((Double) -> Void)?
    var onChange: ((ToolPresets) -> Void)?
    var onEndEditing: (() -> Void)?
    /// A slot editor is about to open (the Pen options close their own palette).
    var onOpenEditor: (() -> Void)?

    private(set) var presets = defaultPenPresets
    private var range = penWidthRange
    private var colorIndex = 0
    private var sizeIndex = 1
    private var liveColor = defaultPenPresets.colors[0]
    private var liveSize = defaultPenPresets.sizes[0]
    private var colorButtons: [UIButton] = []
    private var sizeButtons: [UIButton] = []
    private let colorEditor = ColorPopover()
    private let sizeEditor: SizeControl
    private var editingColor: Int?
    private var editingSize: Int?
    private var inline = true

    override init(frame: CGRect) {
        sizeEditor = SizeControl(range: penWidthRange)
        super.init(frame: frame)
        for index in 0..<5 {
            let button = UIButton(type: .custom)
            button.tag = index
            button.accessibilityIdentifier = "preset-color-\(index)"
            button.addTarget(self, action: #selector(colorTapped(_:)), for: .touchUpInside)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(colorHeld(_:)))
            hold.minimumPressDuration = 0.45
            button.addGestureRecognizer(hold)
            colorButtons.append(button)
            addSubview(button)
        }
        for index in 0..<3 {
            let button = UIButton(type: .system)
            button.tag = index
            button.accessibilityIdentifier = "preset-size-\(index)"
            button.tintColor = BarChrome.ink
            button.addTarget(self, action: #selector(sizeTapped(_:)), for: .touchUpInside)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(sizeHeld(_:)))
            hold.minimumPressDuration = 0.45
            button.addGestureRecognizer(hold)
            sizeButtons.append(button)
            addSubview(button)
        }
        colorEditor.isHidden = true
        sizeEditor.isHidden = true
        colorEditor.onPick = { [weak self] color in
            guard let self, let index = self.editingColor else { return }
            RecentColors.note(color)
            self.fill(slot: index, with: color)
        }
        colorEditor.onCustom = { [weak self] in self?.pickCustomColor() }
        sizeEditor.onEndEditing = { [weak self] in self?.onEndEditing?() }
        sizeEditor.onCommit = { [weak self] value in
            guard let self, let index = self.editingSize else { return }
            self.presets.sizes[index] = value
            self.sizeIndex = index
            self.onChange?(self.presets)
            self.onSize?(value)
            self.closeEditors()
            self.refresh()
        }
        addSubview(colorEditor)
        addSubview(sizeEditor)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Marks the slot that equals the live colour or width. No slot is marked when nothing matches.
    func show(_ presets: ToolPresets, range: WidthRange, color: Rgba, width: Double) {
        self.presets = presets
        self.range = range
        sizeEditor.range = range
        liveColor = color
        liveSize = width
        colorIndex = presets.colors.firstIndex { $0.r == color.r && $0.g == color.g && $0.b == color.b } ?? -1
        sizeIndex = presets.sizes.firstIndex { abs($0 - width) < 1e-6 } ?? -1
        closeEditors()
        refresh()
    }

    func setInline(_ inline: Bool) {
        self.inline = inline
        colorButtons[3].isHidden = inline
        colorButtons[4].isHidden = inline
        setNeedsLayout()
    }

    var activeColor: Rgba { liveColor }
    var activeSize: Double { liveSize }
    var sizes: [Double] { presets.sizes }

    private func fill(slot index: Int, with color: Rgba) {
        presets.colors[index] = color
        colorIndex = index
        onChange?(presets)
        onColor?(color)
        closeEditors()
        refresh()
    }

    private func openColorEditor(_ index: Int) {
        onOpenEditor?()
        editingSize = nil
        sizeEditor.isHidden = true
        editingColor = index
        colorEditor.reload()
        colorEditor.isHidden = false
        setNeedsLayout()
    }

    private func pickCustomColor() {
        guard let index = editingColor else { return }
        // Pen and Highlighter share this bar: the picked colour belongs to the one it was opened for.
        let openedFor = range
        closeEditors()
        ColorPickerController.present(
            from: self,
            color: presets.colors[index],
            onDone: { [weak self] color in
                guard let self, self.range == openedFor else { return }
                self.fill(slot: index, with: color)
            },
            onClose: { [weak self] in self?.onEndEditing?() }
        )
    }

    func closeEditors() {
        editingColor = nil
        editingSize = nil
        colorEditor.isHidden = true
        sizeEditor.isHidden = true
        sizeEditor.field.resignFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let slot: CGFloat = 30
        var x: CGFloat = 0
        for (index, button) in colorButtons.enumerated() {
            if inline && index >= 3 { continue }
            button.frame = CGRect(x: x, y: 0, width: slot, height: bounds.height)
            x += slot + 2
        }
        x += 6
        for button in sizeButtons {
            button.frame = CGRect(x: x, y: 0, width: slot, height: bounds.height)
            x += slot + 2
        }
        colorEditor.frame = CGRect(origin: CGPoint(x: 0, y: bounds.height + 6), size: colorEditor.preferredSize)
        sizeEditor.frame = CGRect(x: 0, y: bounds.height + 6, width: 160, height: 52)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) { return true }
        if !colorEditor.isHidden, colorEditor.frame.contains(point) { return true }
        if !sizeEditor.isHidden, sizeEditor.frame.contains(point) { return true }
        return false
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !colorEditor.isHidden {
            let local = colorEditor.convert(point, from: self)
            if let hit = colorEditor.hitTest(local, with: event) { return hit }
        }
        if !sizeEditor.isHidden {
            let local = sizeEditor.convert(point, from: self)
            if let hit = sizeEditor.hitTest(local, with: event) { return hit }
        }
        return super.hitTest(point, with: event)
    }

    private func refresh() {
        let ink = activeColor
        for (index, button) in colorButtons.enumerated() {
            let color = presets.colors[index]
            button.accessibilityLabel = "Colour slot \(index + 1): \(colorName(color))"
            button.setTitle(nil, for: .normal)
            button.subviews.filter { $0.accessibilityIdentifier == "swatch" }.forEach { $0.removeFromSuperview() }
            let swatch = UIView(frame: CGRect(x: 4, y: 11, width: 22, height: 22))
            swatch.isUserInteractionEnabled = false
            swatch.accessibilityIdentifier = "swatch"
            swatch.backgroundColor = BarChrome.uiColor(color)
            swatch.layer.cornerRadius = 11
            if index == colorIndex {
                let ring = CAShapeLayer()
                ring.path = UIBezierPath(ovalIn: CGRect(x: -3, y: -3, width: 28, height: 28)).cgPath
                ring.fillColor = UIColor.clear.cgColor
                ring.strokeColor = BarChrome.ring.cgColor
                ring.lineWidth = 2
                swatch.layer.addSublayer(ring)
            } else {
                swatch.layer.borderWidth = 1
                swatch.layer.borderColor = UIColor(white: 0, alpha: 0.35).cgColor
            }
            button.addSubview(swatch)
        }
        let highlighter = range.max > 20
        for (index, button) in sizeButtons.enumerated() {
            let size = presets.sizes[index]
            button.setTitle(nil, for: .normal)
            button.accessibilityLabel = "Size slot \(index + 1): \(formatPointSize(size)) pt"
            button.subviews.filter { $0.accessibilityIdentifier == "dot" }.forEach { $0.removeFromSuperview() }
            let cap: CGFloat = highlighter ? 22 : 20
            let factor: CGFloat = highlighter ? 0.8 : 3.2
            let diameter = max(4, min(cap, 3 + CGFloat(size) * factor))
            let dot = UIView(frame: CGRect(x: (30 - diameter) / 2, y: (44 - diameter) / 2, width: diameter, height: diameter))
            dot.isUserInteractionEnabled = false
            dot.accessibilityIdentifier = "dot"
            dot.backgroundColor = BarChrome.uiColor(ink)
            dot.layer.cornerRadius = diameter / 2
            button.addSubview(dot)
            button.backgroundColor = index == sizeIndex ? BarChrome.pressed : .clear
            button.layer.cornerRadius = 10
        }
    }

    @objc private func colorTapped(_ sender: UIButton) {
        let index = sender.tag
        if colorIndex == index, editingColor != index {
            openColorEditor(index)
            return
        }
        colorIndex = index
        liveColor = presets.colors[index]
        closeEditors()
        onColor?(presets.colors[index])
        refresh()
    }

    @objc private func colorHeld(_ sender: UILongPressGestureRecognizer) {
        guard sender.state == .began, let button = sender.view as? UIButton else { return }
        openColorEditor(button.tag)
    }

    @objc private func sizeTapped(_ sender: UIButton) {
        let index = sender.tag
        if sizeIndex == index, editingSize != index {
            onOpenEditor?()
            editingColor = nil
            colorEditor.isHidden = true
            editingSize = index
            sizeEditor.isHidden = false
            sizeEditor.begin(value: presets.sizes[index])
            return
        }
        sizeIndex = index
        liveSize = presets.sizes[index]
        closeEditors()
        onSize?(presets.sizes[index])
        refresh()
    }

    @objc private func sizeHeld(_ sender: UILongPressGestureRecognizer) {
        guard sender.state == .began, let button = sender.view as? UIButton else { return }
        onOpenEditor?()
        editingColor = nil
        colorEditor.isHidden = true
        editingSize = button.tag
        sizeEditor.isHidden = false
        sizeEditor.begin(value: presets.sizes[button.tag])
    }
}
