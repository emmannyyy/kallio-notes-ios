import UIKit
import XoppCore

/// Five colour slots and three size slots. Tap applies. Tap the slot in use, or hold it, to edit.
final class PenPresetsBar: UIView {
    var onColor: ((Rgba) -> Void)?
    var onSize: ((Double) -> Void)?
    var onChange: ((ToolPresets) -> Void)?

    private(set) var presets = defaultPenPresets
    private var range = penWidthRange
    private var colorIndex = 0
    private var sizeIndex = 1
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
            self.presets.colors[index] = color
            self.colorIndex = index
            self.onChange?(self.presets)
            self.onColor?(color)
            self.closeEditors()
            self.refresh()
        }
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

    func show(_ presets: ToolPresets, range: WidthRange, colorIndex: Int, sizeIndex: Int) {
        self.presets = presets
        self.range = range
        self.colorIndex = colorIndex
        self.sizeIndex = sizeIndex
        closeEditors()
        refresh()
    }

    func setInline(_ inline: Bool) {
        self.inline = inline
        colorButtons[3].isHidden = inline
        colorButtons[4].isHidden = inline
        setNeedsLayout()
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
        colorEditor.frame = CGRect(x: 0, y: bounds.height + 6, width: 208, height: 80)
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
        for (index, button) in colorButtons.enumerated() {
            let color = presets.colors[index]
            button.accessibilityLabel = "Colour slot \(index + 1): \(colorName(color))"
            button.subviews.filter { $0.accessibilityIdentifier == "swatch" }.forEach { $0.removeFromSuperview() }
            let swatch = UIView(frame: CGRect(x: 4, y: 11, width: 22, height: 22))
            swatch.isUserInteractionEnabled = false
            swatch.accessibilityIdentifier = "swatch"
            swatch.backgroundColor = BarChrome.uiColor(color)
            swatch.layer.cornerRadius = 11
            swatch.layer.borderWidth = index == colorIndex ? 2 : 1
            swatch.layer.borderColor = (index == colorIndex ? BarChrome.accent : UIColor(white: 0, alpha: 0.35)).cgColor
            button.addSubview(swatch)
        }
        for (index, button) in sizeButtons.enumerated() {
            let size = presets.sizes[index]
            button.setTitle(formatPointSize(size), for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
            button.accessibilityLabel = "Size slot \(index + 1): \(formatPointSize(size)) pt"
            button.backgroundColor = index == sizeIndex ? BarChrome.pressed : .clear
            button.layer.cornerRadius = 10
        }
    }

    @objc private func colorTapped(_ sender: UIButton) {
        let index = sender.tag
        if colorIndex == index, editingColor != index {
            editingSize = nil
            sizeEditor.isHidden = true
            editingColor = index
            colorEditor.isHidden = false
            return
        }
        colorIndex = index
        closeEditors()
        onColor?(presets.colors[index])
        refresh()
    }

    @objc private func colorHeld(_ sender: UILongPressGestureRecognizer) {
        guard sender.state == .began, let button = sender.view as? UIButton else { return }
        editingSize = nil
        sizeEditor.isHidden = true
        editingColor = button.tag
        colorEditor.isHidden = false
    }

    @objc private func sizeTapped(_ sender: UIButton) {
        let index = sender.tag
        if sizeIndex == index, editingSize != index {
            editingColor = nil
            colorEditor.isHidden = true
            editingSize = index
            sizeEditor.isHidden = false
            sizeEditor.begin(value: presets.sizes[index])
            return
        }
        sizeIndex = index
        closeEditors()
        onSize?(presets.sizes[index])
        refresh()
    }

    @objc private func sizeHeld(_ sender: UILongPressGestureRecognizer) {
        guard sender.state == .began, let button = sender.view as? UIButton else { return }
        editingColor = nil
        colorEditor.isHidden = true
        editingSize = button.tag
        sizeEditor.isHidden = false
        sizeEditor.begin(value: presets.sizes[button.tag])
    }
}
