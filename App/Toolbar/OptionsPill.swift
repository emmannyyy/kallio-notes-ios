import UIKit
import XoppCore

/// Floats under the bar. The bar itself does not change size when this opens.
final class OptionsPill: UIView {
    var onEraserMode: ((EraserMode) -> Void)?
    /// ERS-04: the eraser leaves pen ink alone and only takes highlighter strokes.
    var onEraserHighlighterOnly: ((Bool) -> Void)?
    var onSelectMode: ((Bool) -> Void)?
    var onTextFont: ((String) -> Void)?
    var onTextSize: ((Double) -> Void)?
    var onTextColor: ((Rgba) -> Void)?
    /// Select tool: recolour the selection (SEL-08; web keeps this in the Select options too).
    var onSelectColor: ((Rgba) -> Void)?
    /// Select tool: restyle the selection's stroke width (SEL-08).
    var onSelectWidth: ((Double) -> Void)?
    /// Select tool: resizing keeps the strokes' width (SEL-05).
    var onKeepWidth: ((Bool) -> Void)?
    private var widthButtons: [UIButton] = []
    let keepWidth = UIButton(type: .system)
    private var keepWidthOn = false
    var onFormula: (() -> Void)?
    let whole = UIButton(type: .system)
    let split = UIButton(type: .system)
    let highlighterOnly = UIButton(type: .system)
    private var highlighterOnlyOn = false
    let rect = UIButton(type: .system)
    let lasso = UIButton(type: .system)
    let note = UILabel()
    private var fontButtons: [UIButton] = []
    private var sizeButtons: [UIButton] = []
    private var colorButtons: [UIButton] = []
    private let formula = UIButton(type: .system)
    private var mode: Mode = .note
    private var textFont = TextFonts.default
    private var textSize = TextFonts.defaultSize
    private var textColor = black

    private enum Mode { case eraser, select, note, text }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 16
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        style(whole, title: "Whole stroke", identifier: "eraser-stroke")
        style(split, title: "Split stroke", identifier: "eraser-standard")
        whole.addTarget(self, action: #selector(pickWhole), for: .touchUpInside)
        split.addTarget(self, action: #selector(pickSplit), for: .touchUpInside)
        style(highlighterOnly, title: "Highlighter only", identifier: "eraser-highlighter-only")
        highlighterOnly.addTarget(self, action: #selector(toggleHighlighterOnly), for: .touchUpInside)
        iconChoice(rect, image: ToolbarIcon.selectRect, label: "Rectangle select", identifier: "select-rect")
        iconChoice(lasso, image: ToolbarIcon.select, label: "Lasso select", identifier: "select-lasso")
        rect.addTarget(self, action: #selector(pickRect), for: .touchUpInside)
        lasso.addTarget(self, action: #selector(pickLasso), for: .touchUpInside)
        note.font = .systemFont(ofSize: 15)
        note.textColor = BarChrome.ink
        note.numberOfLines = 2
        addSubview(whole)
        addSubview(split)
        addSubview(highlighterOnly)
        highlighterOnly.isHidden = true
        addSubview(rect)
        addSubview(lasso)
        addSubview(note)
        rect.isHidden = true
        lasso.isHidden = true
        for (index, family) in TextFonts.families.enumerated() {
            let button = UIButton(type: .system)
            button.setTitle(TextFonts.label(family), for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            button.setTitleColor(BarChrome.ink, for: .normal)
            button.accessibilityIdentifier = "font-\(index)"
            button.accessibilityLabel = family
            button.tag = index
            button.layer.cornerRadius = 8
            button.addTarget(self, action: #selector(pickFont(_:)), for: .touchUpInside)
            button.isHidden = true
            fontButtons.append(button)
            addSubview(button)
        }
        for (index, size) in TextFonts.sizes.enumerated() {
            let button = UIButton(type: .system)
            button.setTitle(String(Int(size)), for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            button.accessibilityIdentifier = "text-size-\(Int(size))"
            button.accessibilityLabel = "Text size \(Int(size))"
            button.tag = index
            button.layer.cornerRadius = 8
            button.addTarget(self, action: #selector(pickSize(_:)), for: .touchUpInside)
            button.isHidden = true
            sizeButtons.append(button)
            addSubview(button)
        }
        for (index, entry) in paletteColors.enumerated() {
            let button = UIButton(type: .custom)
            button.backgroundColor = BarChrome.uiColor(entry.color)
            button.layer.cornerRadius = 12
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor(white: 0, alpha: 0.35).cgColor
            button.accessibilityLabel = entry.name
            button.accessibilityIdentifier = "text-color-\(index)"
            button.tag = index
            button.addTarget(self, action: #selector(pickColor(_:)), for: .touchUpInside)
            button.isHidden = true
            colorButtons.append(button)
            addSubview(button)
        }
        for (index, size) in defaultPenPresets.sizes.enumerated() {
            let button = UIButton(type: .custom)
            let dot = CGFloat(4 + index * 4)
            button.setImage(Self.dot(diameter: dot), for: .normal)
            button.tintColor = BarChrome.ink
            button.backgroundColor = BarChrome.pressed
            button.layer.cornerRadius = 10
            button.accessibilityIdentifier = "select-size-\(index)"
            button.accessibilityLabel = "Stroke width \(size)"
            button.tag = index
            button.addTarget(self, action: #selector(pickSelectWidth(_:)), for: .touchUpInside)
            button.isHidden = true
            widthButtons.append(button)
            addSubview(button)
        }
        style(keepWidth, title: "Keep width", identifier: "selection-keep-width")
        keepWidth.accessibilityLabel = "Keep width"
        keepWidth.addTarget(self, action: #selector(toggleKeepWidth), for: .touchUpInside)
        keepWidth.isHidden = true
        addSubview(keepWidth)
        formula.setTitle("Formula", for: .normal)
        formula.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        formula.setTitleColor(BarChrome.ink, for: .normal)
        formula.backgroundColor = BarChrome.pressed
        formula.layer.cornerRadius = 8
        formula.accessibilityIdentifier = "tool-latex"
        formula.accessibilityLabel = "Formula"
        formula.addTarget(self, action: #selector(pickFormula), for: .touchUpInside)
        formula.isHidden = true
        addSubview(formula)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func showEraser(mode: EraserMode, highlighterOnly only: Bool = false) {
        self.mode = .eraser
        isHidden = false
        showChoices(text: false)
        whole.isHidden = false
        split.isHidden = false
        highlighterOnly.isHidden = false
        highlighterOnlyOn = only
        mark(highlighterOnly, on: only)
        highlighterOnly.accessibilityValue = only ? "on" : "off"
        highlighterOnly.accessibilityTraits = only ? [.button, .selected] : .button
        note.isHidden = true
        rect.isHidden = true
        lasso.isHidden = true
        mark(whole, on: mode == .stroke)
        mark(split, on: mode == .standard)
        accessibilityLabel = "Eraser options"
    }

    func showSelect(lasso on: Bool, keepWidth keep: Bool = false) {
        mode = .select
        isHidden = false
        showChoices(text: false)
        for button in widthButtons { button.isHidden = false }
        keepWidth.isHidden = false
        keepWidthOn = keep
        mark(keepWidth, on: keep)
        keepWidth.accessibilityValue = keep ? "on" : "off"
        whole.isHidden = true
        split.isHidden = true
        highlighterOnly.isHidden = true
        note.isHidden = true
        rect.isHidden = false
        lasso.isHidden = false
        mark(rect, on: !on)
        mark(lasso, on: on)
        rect.accessibilityTraits = on ? .button : [.button, .selected]
        lasso.accessibilityTraits = on ? [.button, .selected] : .button
        showColors(identifierPrefix: "select-color")
        accessibilityLabel = "Select options"
        setNeedsLayout()
    }

    func showNote(_ text: String) {
        mode = .note
        isHidden = false
        showChoices(text: false)
        whole.isHidden = true
        split.isHidden = true
        highlighterOnly.isHidden = true
        rect.isHidden = true
        lasso.isHidden = true
        note.isHidden = false
        note.text = text
        accessibilityLabel = "Tool options"
    }

    func showText(font: String, size: Double, color: Rgba) {
        mode = .text
        textFont = font
        textSize = size
        textColor = color
        isHidden = false
        whole.isHidden = true
        split.isHidden = true
        highlighterOnly.isHidden = true
        rect.isHidden = true
        lasso.isHidden = true
        note.isHidden = true
        showChoices(text: true)
        for (index, button) in colorButtons.enumerated() { button.accessibilityIdentifier = "text-color-\(index)" }
        refreshText()
        accessibilityLabel = "Text options"
        setNeedsLayout()
    }

    func fittingSize(maxWidth: CGFloat) -> CGSize {
        if mode == .text {
            return CGSize(width: min(640, max(360, maxWidth)), height: 118)
        }
        if mode == .eraser { return CGSize(width: 412, height: 52) }
        if mode == .select {
            // A narrow window (Split View) puts "Keep width" on its own row.
            return maxWidth >= Self.selectWidth
                ? CGSize(width: Self.selectWidth, height: 92)
                : CGSize(width: maxWidth, height: 136)
        }
        return CGSize(width: 280, height: 52)
    }

    func hide() {
        isHidden = true
        mode = .note
        showChoices(text: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        whole.frame = CGRect(x: 8, y: 8, width: 122, height: 36)
        split.frame = CGRect(x: 138, y: 8, width: 122, height: 36)
        highlighterOnly.frame = CGRect(x: 268, y: 8, width: 136, height: 36)
        note.frame = bounds.insetBy(dx: 12, dy: 8)
        if mode == .select {
            layoutSelect()
            return
        }
        guard mode == .text else { return }
        var x: CGFloat = 8
        for button in fontButtons {
            let width = button.sizeThatFits(CGSize(width: 200, height: 32)).width + 16
            button.frame = CGRect(x: x, y: 8, width: width, height: 32)
            x += width + 4
        }
        x = 8
        for button in sizeButtons {
            button.frame = CGRect(x: x, y: 44, width: 44, height: 32)
            x += 48
        }
        formula.frame = CGRect(x: x + 4, y: 44, width: 88, height: 32)
        x = formula.frame.maxX + 8
        for button in colorButtons {
            button.frame = CGRect(x: x, y: 48, width: 24, height: 24)
            x += 28
        }
    }

    private static let selectWidth: CGFloat = 370

    /// Rectangle, lasso, the three widths, "Keep width", then the colours.
    private func layoutSelect() {
        let narrow = bounds.width < Self.selectWidth
        rect.frame = CGRect(x: 8, y: 8, width: 44, height: 44)
        lasso.frame = CGRect(x: 56, y: 8, width: 44, height: 44)
        for (index, button) in widthButtons.enumerated() {
            button.frame = CGRect(x: 112 + CGFloat(index) * 42, y: 12, width: 36, height: 36)
        }
        keepWidth.frame = narrow
            ? CGRect(x: 8, y: 60, width: 120, height: 36)
            : CGRect(x: 112 + CGFloat(widthButtons.count) * 42 + 4, y: 12, width: 120, height: 36)
        // The colours close up rather than run off a 320 pt window.
        let step = min(28, (bounds.width - 40) / CGFloat(max(colorButtons.count - 1, 1)))
        for (index, button) in colorButtons.enumerated() {
            button.frame = CGRect(x: 8 + CGFloat(index) * step, y: narrow ? 104 : 60, width: 24, height: 24)
        }
    }

    private func iconChoice(_ button: UIButton, image: UIImage, label: String, identifier: String) {
        button.setImage(image, for: .normal)
        button.accessibilityLabel = label
        button.accessibilityIdentifier = identifier
        button.layer.cornerRadius = 10
    }

    private func style(_ button: UIButton, title: String, identifier: String) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(BarChrome.ink, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        button.accessibilityIdentifier = identifier
        button.layer.cornerRadius = 10
    }

    private func mark(_ button: UIButton, on: Bool) {
        button.backgroundColor = on ? BarChrome.accent : BarChrome.pressed
        button.setTitleColor(on ? .white : BarChrome.ink, for: .normal)
        button.tintColor = on ? BarChrome.onAccent : BarChrome.ink
    }

    @objc private func pickWhole() { onEraserMode?(.stroke) }
    @objc private func pickSplit() { onEraserMode?(.standard) }
    @objc private func toggleHighlighterOnly() { onEraserHighlighterOnly?(!highlighterOnlyOn) }
    @objc private func pickSelectWidth(_ sender: UIButton) {
        guard defaultPenPresets.sizes.indices.contains(sender.tag) else { return }
        onSelectWidth?(defaultPenPresets.sizes[sender.tag])
    }
    @objc private func toggleKeepWidth() { onKeepWidth?(!keepWidthOn) }

    private static func dot(diameter: CGFloat) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.black.setFill()
            context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysTemplate)
    }

    @objc private func pickRect() { onSelectMode?(false) }
    @objc private func pickLasso() { onSelectMode?(true) }

    @objc private func pickFont(_ sender: UIButton) {
        guard TextFonts.families.indices.contains(sender.tag) else { return }
        textFont = TextFonts.families[sender.tag]
        refreshText()
        onTextFont?(textFont)
    }

    @objc private func pickSize(_ sender: UIButton) {
        guard TextFonts.sizes.indices.contains(sender.tag) else { return }
        textSize = TextFonts.sizes[sender.tag]
        refreshText()
        onTextSize?(textSize)
    }

    @objc private func pickFormula() { onFormula?() }

    @objc private func pickColor(_ sender: UIButton) {
        guard paletteColors.indices.contains(sender.tag) else { return }
        if mode == .select {
            onSelectColor?(paletteColors[sender.tag].color)
            return
        }
        textColor = paletteColors[sender.tag].color
        refreshText()
        onTextColor?(textColor)
    }

    private func showChoices(text: Bool) {
        for button in widthButtons { button.isHidden = true }
        keepWidth.isHidden = true
        for button in fontButtons { button.isHidden = !text }
        for button in sizeButtons { button.isHidden = !text }
        for button in colorButtons { button.isHidden = !text }
        formula.isHidden = !text
    }

    /// The colour row alone (no ring: a selection can mix colours).
    private func showColors(identifierPrefix: String) {
        for (index, button) in colorButtons.enumerated() {
            button.isHidden = false
            button.accessibilityIdentifier = "\(identifierPrefix)-\(index)"
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor(white: 0, alpha: 0.35).cgColor
        }
    }

    private func refreshText() {
        for (index, button) in fontButtons.enumerated() {
            let on = TextFonts.families[index] == textFont
            button.backgroundColor = on ? BarChrome.accent : BarChrome.pressed
            button.setTitleColor(on ? .white : BarChrome.ink, for: .normal)
        }
        for (index, button) in sizeButtons.enumerated() {
            let on = TextFonts.sizes[index] == textSize
            button.backgroundColor = on ? BarChrome.accent : BarChrome.pressed
            button.setTitleColor(on ? .white : BarChrome.ink, for: .normal)
        }
        for (index, button) in colorButtons.enumerated() {
            let on = paletteColors[index].color.r == textColor.r
                && paletteColors[index].color.g == textColor.g
                && paletteColors[index].color.b == textColor.b
            button.layer.borderWidth = on ? 2 : 1
            button.layer.borderColor = (on ? BarChrome.accent : UIColor(white: 0, alpha: 0.35)).cgColor
        }
    }
}
