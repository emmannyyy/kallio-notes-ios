import UIKit
import XoppCore

/// The tool-options card (second tap on the active tool). Favourites, colour, size, and the
/// tool's own settings. It floats under the bar and does not change the bar's height.
final class ToolPopover: UIView {
    let colorButton = UIButton(type: .custom)
    let sizeReadout = UILabel()
    let ball = UIButton(type: .system)
    let fountain = UIButton(type: .system)
    let stabilizer = UIButton(type: .system)
    private let colorDot = UIView()
    private let caret = UILabel()
    private var styleButtons: [UIButton] = []
    private var shapeButtons: [UIButton] = []
    private var highlightButtons: [UIButton] = []
    private weak var presets: PenPresetsBar?
    private var mode: CanvasTool = .pen
    /// The highlighter's Box is a filled area with a hairline edge: always solid, so no line style.
    private var boxHighlight = false
    private var showsLineStyle: Bool { !(mode == .highlighter && boxHighlight) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 1).cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        clipsToBounds = false
        isHidden = true

        colorDot.isUserInteractionEnabled = false
        colorDot.layer.cornerRadius = 13
        colorButton.addSubview(colorDot)
        caret.text = "▾"
        caret.font = .systemFont(ofSize: 11)
        caret.textColor = BarChrome.muted
        caret.isUserInteractionEnabled = false
        colorButton.addSubview(caret)
        colorButton.accessibilityIdentifier = "colour-button"
        addSubview(colorButton)

        sizeReadout.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        sizeReadout.textColor = BarChrome.muted
        addSubview(sizeReadout)

        for (index, style) in LineStyle.allCases.enumerated() {
            let button = UIButton(type: .system)
            button.setImage(ToolbarIcon.lineStyle(style), for: .normal)
            button.accessibilityLabel = style.label
            button.accessibilityIdentifier = "line-style-\(style.rawValue)"
            button.tag = index
            BarChrome.chip(button, on: style == .solid)
            styleButtons.append(button)
            addSubview(button)
        }

        styleChoice(ball, title: "Ball pen", identifier: "pen-ball")
        styleChoice(fountain, title: "Fountain pen", identifier: "pen-fountain")
        stabilizer.showsMenuAsPrimaryAction = true
        stabilizer.layer.cornerRadius = 8
        stabilizer.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        stabilizer.accessibilityLabel = "Stabiliser"
        addSubview(ball)
        addSubview(fountain)
        addSubview(stabilizer)

        for option in shapes {
            let button = UIButton(type: .system)
            button.setTitle(option.label, for: .normal)
            button.accessibilityLabel = option.label
            button.tag = shapeButtons.count
            button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            button.layer.cornerRadius = 8
            button.contentEdgeInsets = .init(top: 0, left: 8, bottom: 0, right: 8)
            shapeButtons.append(button)
            addSubview(button)
        }
        let highlightLabels = ["Freehand", "Straight", "Box"]
        for (index, title) in highlightLabels.enumerated() {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.accessibilityLabel = "Highlight \(title.lowercased())"
            button.tag = index
            button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            button.layer.cornerRadius = 8
            highlightButtons.append(button)
            addSubview(button)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func embed(_ presets: PenPresetsBar) {
        self.presets = presets
        if presets.superview !== self {
            presets.removeFromSuperview()
            addSubview(presets)
        }
        presets.setInline(false)
        presets.isHidden = false
        bringSubviewToFront(presets)
    }

    func detachPresets() {
        presets = nil
    }

    func showPen() { show(.pen) }
    func showHighlighter() { show(.highlighter) }
    func showShapes() { show(.shape) }

    func reflect(
        penType: PenType,
        stabilizer level: StabilizerLevel,
        color: Rgba,
        size: Double,
        style: LineStyle,
        shape: ShapeKind,
        highlight: HighlightShape
    ) {
        colorDot.backgroundColor = BarChrome.uiColor(color)
        colorDot.layer.borderWidth = 1
        colorDot.layer.borderColor = UIColor(white: 0, alpha: 0.35).cgColor
        colorButton.accessibilityLabel = "Colour: \(colorName(color))"
        sizeReadout.text = "•  \(formatPointSize(size))"
        sizeReadout.accessibilityLabel = "Size \(formatPointSize(size))"
        boxHighlight = highlight == .rect
        for button in styleButtons { button.isHidden = !showsLineStyle }
        setNeedsLayout()
        for (index, option) in LineStyle.allCases.enumerated() where styleButtons.indices.contains(index) {
            let button = styleButtons[index]
            let on = option == style
            BarChrome.chip(button, on: on)
            button.accessibilityValue = on ? "selected" : nil
            if on { button.accessibilityTraits.insert(.selected) } else { button.accessibilityTraits.remove(.selected) }
        }
        BarChrome.chip(ball, on: penType == .ball)
        ball.setTitleColor(penType == .ball ? BarChrome.onAccent : BarChrome.ink, for: .normal)
        BarChrome.chip(fountain, on: penType == .fountain)
        fountain.setTitleColor(penType == .fountain ? BarChrome.onAccent : BarChrome.ink, for: .normal)
        let name = level.rawValue.prefix(1).uppercased() + level.rawValue.dropFirst()
        stabilizer.setTitle("Stabiliser  \(name)  ▾", for: .normal)
        stabilizer.backgroundColor = BarChrome.chip
        stabilizer.setTitleColor(BarChrome.ink, for: .normal)
        for (index, button) in shapeButtons.enumerated() {
            let on = shapes[index].id == shape
            BarChrome.chip(button, on: on)
            button.setTitleColor(on ? BarChrome.onAccent : BarChrome.ink, for: .normal)
        }
        let highlightOn = [HighlightShape.free, .line, .rect]
        for (index, button) in highlightButtons.enumerated() {
            let on = highlightOn[index] == highlight
            BarChrome.chip(button, on: on)
            button.setTitleColor(on ? BarChrome.onAccent : BarChrome.ink, for: .normal)
        }
    }

    func styleButton(_ index: Int) -> UIButton? {
        styleButtons.indices.contains(index) ? styleButtons[index] : nil
    }

    func shapeButton(_ index: Int) -> UIButton? {
        shapeButtons.indices.contains(index) ? shapeButtons[index] : nil
    }

    func highlightButton(_ index: Int) -> UIButton? {
        highlightButtons.indices.contains(index) ? highlightButtons[index] : nil
    }

    /// Card width: 372 pt, narrower only when the window is (compact Split View).
    static func cardWidth(for available: CGFloat) -> CGFloat {
        available > 0 ? min(372, max(280, available - 16)) : 372
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        _ = arrange(width: bounds.width, apply: true)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = Self.cardWidth(for: size.width)
        return CGSize(width: width, height: arrange(width: width, apply: false))
    }

    /// Lays the rows out top to bottom and returns the card height. `apply: false` only measures.
    /// Pen: favourites, colour + size, line style, ball / fountain, stabiliser.
    /// Highlighter: favourites, colour + size, line style (not for Box), freehand / straight / box.
    /// Shapes: the shape kinds, then the line style (shapes use the pen's).
    private func arrange(width: CGFloat, apply: Bool) -> CGFloat {
        func place(_ view: UIView?, _ rect: CGRect) {
            if apply { view?.frame = rect }
        }
        var y: CGFloat = 10
        if mode == .shape {
            var x: CGFloat = 12
            let font = UIFont.systemFont(ofSize: 14, weight: .medium)
            for button in shapeButtons {
                let title = button.title(for: .normal) ?? ""
                let w = max(64, (title as NSString).size(withAttributes: [.font: font]).width + 20)
                if x + w > width - 12 {
                    x = 12
                    y += 40
                }
                place(button, CGRect(x: x, y: y, width: w, height: 36))
                x += w + 6
            }
            y += 36 + 8
        } else {
            if let presets, presets.superview === self {
                place(presets, CGRect(x: 12, y: y, width: width - 24, height: 44))
            }
            y = 64
            place(colorButton, CGRect(x: 12, y: y, width: 64, height: 44))
            place(colorDot, CGRect(x: 8, y: 9, width: 26, height: 26))
            place(caret, CGRect(x: 38, y: 12, width: 16, height: 20))
            place(sizeReadout, CGRect(x: 84, y: y, width: width - 96, height: 44))
            y += 50
        }

        let gap: CGFloat = 6
        var x: CGFloat = 12
        if showsLineStyle {
            let count = CGFloat(styleButtons.count)
            let segment = floor((width - 24 - gap * (count - 1)) / count)
            for button in styleButtons {
                place(button, CGRect(x: x, y: y, width: segment, height: 36))
                x += segment + gap
            }
            y += 36 + 8
        }

        if mode == .highlighter {
            let hlCount = CGFloat(max(1, highlightButtons.count))
            let w = floor((width - 24 - gap * (hlCount - 1)) / hlCount)
            x = 12
            for button in highlightButtons {
                place(button, CGRect(x: x, y: y, width: w, height: 36))
                x += w + gap
            }
            y += 36
        } else if mode != .shape {
            place(ball, CGRect(x: 12, y: y, width: 96, height: 36))
            place(fountain, CGRect(x: 114, y: y, width: 124, height: 36))
            place(stabilizer, CGRect(x: 12, y: y + 42, width: width - 24, height: 36))
            y += 42 + 36
        } else {
            y -= 8
        }
        return y + 14
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if bounds.contains(point) { return true }
        if let presets, presets.superview === self, presets.point(inside: presets.convert(point, from: self), with: event) { return true }
        return false
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let presets, presets.superview === self {
            let local = presets.convert(point, from: self)
            if let hit = presets.hitTest(local, with: event), hit !== presets { return hit }
        }
        return super.hitTest(point, with: event)
    }

    private func show(_ tool: CanvasTool) {
        mode = tool
        isHidden = false
        let pen = tool == .pen
        let highlight = tool == .highlighter
        colorButton.isHidden = tool == .shape
        sizeReadout.isHidden = tool == .shape
        for button in styleButtons { button.isHidden = !showsLineStyle }
        ball.isHidden = !pen
        fountain.isHidden = !pen
        stabilizer.isHidden = !pen
        if let presets, presets.superview === self {
            presets.isHidden = tool == .shape
        }
        for button in shapeButtons { button.isHidden = tool != .shape }
        for button in highlightButtons { button.isHidden = !highlight }
        accessibilityLabel = pen ? "Pen options" : highlight ? "Highlighter options" : "Shapes options"
        setNeedsLayout()
    }

    private func styleChoice(_ button: UIButton, title: String, identifier: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        button.accessibilityLabel = title
        button.accessibilityIdentifier = identifier
        button.layer.cornerRadius = 8
        addSubview(button)
    }
}
