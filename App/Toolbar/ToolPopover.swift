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
    private var shapeButtons: [UIButton] = []
    private var highlightButtons: [UIButton] = []
    private weak var presets: PenPresetsBar?
    private var mode: CanvasTool = .pen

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

    func showPen() { show(.pen) }
    func showHighlighter() { show(.highlighter) }
    func showShapes() { show(.shape) }

    func reflect(penType: PenType, stabilizer level: StabilizerLevel, color: Rgba, size: Double, shape: ShapeKind, highlight: HighlightShape) {
        colorDot.backgroundColor = BarChrome.uiColor(color)
        colorDot.layer.borderWidth = 1
        colorDot.layer.borderColor = UIColor(white: 0, alpha: 0.35).cgColor
        colorButton.accessibilityLabel = "Colour: \(colorName(color))"
        sizeReadout.text = "•  \(formatPointSize(size))"
        sizeReadout.accessibilityLabel = "Size \(formatPointSize(size))"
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

    func shapeButton(_ index: Int) -> UIButton? {
        shapeButtons.indices.contains(index) ? shapeButtons[index] : nil
    }

    func highlightButton(_ index: Int) -> UIButton? {
        highlightButtons.indices.contains(index) ? highlightButtons[index] : nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        presets?.frame = CGRect(x: 12, y: 10, width: width - 24, height: 44)
        let row2: CGFloat = mode == .shape ? 10 : 64
        colorButton.frame = CGRect(x: 12, y: row2, width: 64, height: 44)
        colorDot.frame = CGRect(x: 8, y: 9, width: 26, height: 26)
        caret.frame = CGRect(x: 38, y: 12, width: 16, height: 20)
        sizeReadout.frame = CGRect(x: 84, y: row2, width: 80, height: 44)
        var x: CGFloat = 12
        var y = row2 + (mode == .shape ? 0 : 54)
        if mode == .shape {
            y = 10
            for button in shapeButtons {
                let title = button.title(for: .normal) ?? ""
                let w = max(64, (title as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 14, weight: .medium)]).width + 20)
                if x + w > width - 12 {
                    x = 12
                    y += 40
                }
                button.frame = CGRect(x: x, y: y, width: w, height: 36)
                x += w + 6
            }
        } else if mode == .highlighter {
            x = 12
            y = row2 + 54
            for button in highlightButtons {
                button.frame = CGRect(x: x, y: y, width: 96, height: 36)
                x += 102
            }
        } else {
            ball.frame = CGRect(x: 12, y: y, width: 96, height: 36)
            fountain.frame = CGRect(x: 114, y: y, width: 124, height: 36)
            stabilizer.frame = CGRect(x: 12, y: y + 42, width: width - 24, height: 36)
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        switch mode {
        case .shape: return CGSize(width: 372, height: 148)
        case .highlighter: return CGSize(width: 372, height: 168)
        default: return CGSize(width: 372, height: 210)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if bounds.contains(point) { return true }
        if let presets, presets.point(inside: presets.convert(point, from: self), with: event) { return true }
        return false
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let presets {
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
        ball.isHidden = !pen
        fountain.isHidden = !pen
        stabilizer.isHidden = !pen
        presets?.isHidden = tool == .shape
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
