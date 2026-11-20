import UIKit
import XoppCore

enum CanvasTool: String {
    case pen
    case highlighter
    case eraser
}

/// Pen, highlighter, eraser, three sizes, a few colours, undo and redo. Replaced in M4b.
final class MiniToolbar: UIView {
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

    private var penType: PenType = .fountain
    private var stabilizer: StabilizerLevel = .light
    private var fingerDraws = false
    private var showLatency = false

    private let penButton = UIButton(type: .system)
    private let highlighterButton = UIButton(type: .system)
    private let eraserButton = UIButton(type: .system)
    private let wholeButton = UIButton(type: .system)
    private let splitButton = UIButton(type: .system)
    private let fineButton = UIButton(type: .system)
    private let mediumButton = UIButton(type: .system)
    private let thickButton = UIButton(type: .system)
    private var colorButtons: [UIButton] = []
    private let undoButton = UIButton(type: .system)
    private let redoButton = UIButton(type: .system)
    private let optionsButton = UIButton(type: .system)
    private var tool: CanvasTool = .pen

    private let penWidths = [0.85, 1.41, 2.26]
    private let highlighterWidths = [2.83, 8.5, 19.84]
    private let eraserWidths = [2.83, 8.5, 12]
    private let colors: [Rgba] = [
        Rgba(r: 0x33, g: 0x33, b: 0xcc),
        Rgba(r: 0, g: 0, b: 0),
        Rgba(r: 255, g: 0, b: 0),
        Rgba(r: 255, g: 255, b: 0),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.94)
        layer.cornerRadius = 10
        clipsToBounds = true

        style(penButton, title: "Pen", identifier: "tool-pen", action: #selector(selectPen))
        style(highlighterButton, title: "Marker", identifier: "tool-highlighter", action: #selector(selectHighlighter))
        style(eraserButton, title: "Eraser", identifier: "tool-eraser", action: #selector(selectEraser))
        style(wholeButton, title: "Whole", identifier: "eraser-stroke", action: #selector(selectWhole))
        style(splitButton, title: "Split", identifier: "eraser-standard", action: #selector(selectSplit))
        style(fineButton, title: "Fine", identifier: "size-fine", action: #selector(selectFine))
        style(mediumButton, title: "Med", identifier: "size-medium", action: #selector(selectMedium))
        style(thickButton, title: "Thick", identifier: "size-thick", action: #selector(selectThick))
        let names = ["color-blue", "color-black", "color-red", "color-yellow"]
        for (index, color) in colors.enumerated() {
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = names[index]
            button.backgroundColor = UIColor(
                red: CGFloat(color.r) / 255,
                green: CGFloat(color.g) / 255,
                blue: CGFloat(color.b) / 255,
                alpha: 1
            )
            button.layer.cornerRadius = 6
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor.separator.cgColor
            button.tag = index
            button.addTarget(self, action: #selector(selectColor(_:)), for: .touchUpInside)
            colorButtons.append(button)
            addSubview(button)
        }
        style(undoButton, title: "Undo", identifier: "undo", action: #selector(undo))
        style(redoButton, title: "Redo", identifier: "redo", action: #selector(redo))
        style(optionsButton, title: "Opts", identifier: "tool-options", action: #selector(noop))
        optionsButton.showsMenuAsPrimaryAction = true
        optionsButton.menu = makeMenu()
        undoButton.isEnabled = false
        redoButton.isEnabled = false
        for button in [penButton, highlighterButton, eraserButton, wholeButton, splitButton, fineButton, mediumButton, thickButton, optionsButton, undoButton, redoButton] {
            addSubview(button)
        }
        mark(penButton, on: true)
        mark(mediumButton, on: true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setOptions(penType: PenType, stabilizer: StabilizerLevel, fingerDraws: Bool, showLatency: Bool = false) {
        self.penType = penType
        self.stabilizer = stabilizer
        self.fingerDraws = fingerDraws
        self.showLatency = showLatency
        optionsButton.menu = makeMenu()
    }

    /// Called only when `canUndo` or `canRedo` actually changes.
    func setHistory(canUndo: Bool, canRedo: Bool) {
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let buttons = [penButton, highlighterButton, eraserButton, wholeButton, splitButton, fineButton, mediumButton, thickButton]
            + colorButtons + [optionsButton, undoButton, redoButton]
        let gap: CGFloat = 4
        let count = CGFloat(buttons.count)
        let width = max(36, (bounds.width - gap * (count + 1)) / count)
        var x = gap
        for button in buttons {
            button.frame = CGRect(x: x, y: 6, width: width, height: bounds.height - 12)
            x += width + gap
        }
    }

    private func style(_ button: UIButton, title: String, identifier: String, action: Selector) {
        button.setTitle(title, for: .normal)
        button.accessibilityIdentifier = identifier
        button.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.7
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func mark(_ button: UIButton, on: Bool) {
        button.backgroundColor = on ? UIColor.systemBlue.withAlphaComponent(0.22) : .clear
        button.layer.cornerRadius = 6
    }

    func reflect(tool: CanvasTool, mode: EraserMode) {
        self.tool = tool
        mark(penButton, on: tool == .pen)
        mark(highlighterButton, on: tool == .highlighter)
        mark(eraserButton, on: tool == .eraser)
        mark(wholeButton, on: mode == .stroke)
        mark(splitButton, on: mode == .standard)
    }

    private func widths() -> [Double] {
        switch tool {
        case .highlighter: return highlighterWidths
        case .eraser: return eraserWidths
        case .pen: return penWidths
        }
    }

    @objc private func selectPen() {
        tool = .pen
        mark(penButton, on: true)
        mark(highlighterButton, on: false)
        mark(eraserButton, on: false)
        onTool?(.pen)
        onWidth?(widths()[1])
    }

    @objc private func selectHighlighter() {
        tool = .highlighter
        mark(penButton, on: false)
        mark(highlighterButton, on: true)
        mark(eraserButton, on: false)
        onTool?(.highlighter)
        onWidth?(widths()[1])
    }

    @objc private func selectEraser() {
        tool = .eraser
        mark(penButton, on: false)
        mark(highlighterButton, on: false)
        mark(eraserButton, on: true)
        onTool?(.eraser)
        onWidth?(widths()[1])
    }

    @objc private func selectWhole() {
        mark(wholeButton, on: true)
        mark(splitButton, on: false)
        onEraserMode?(.stroke)
    }

    @objc private func selectSplit() {
        mark(wholeButton, on: false)
        mark(splitButton, on: true)
        onEraserMode?(.standard)
    }

    @objc private func selectFine() { selectWidth(0) }
    @objc private func selectMedium() { selectWidth(1) }
    @objc private func selectThick() { selectWidth(2) }

    private func selectWidth(_ index: Int) {
        mark(fineButton, on: index == 0)
        mark(mediumButton, on: index == 1)
        mark(thickButton, on: index == 2)
        onWidth?(widths()[index])
    }

    @objc private func selectColor(_ sender: UIButton) {
        guard colors.indices.contains(sender.tag) else { return }
        onColor?(colors[sender.tag])
    }

    @objc private func undo() { onUndo?() }
    @objc private func redo() { onRedo?() }
    @objc private func noop() {}

    private func makeMenu() -> UIMenu {
        let fountain = UIAction(title: "Fountain pen", state: penType == .fountain ? .on : .off) { [weak self] _ in
            self?.onPenType?(.fountain)
        }
        let ball = UIAction(title: "Ball pen", state: penType == .ball ? .on : .off) { [weak self] _ in
            self?.onPenType?(.ball)
        }
        let off = UIAction(title: "Stabiliser off", state: stabilizer == .off ? .on : .off) { [weak self] _ in
            self?.onStabilizer?(.off)
        }
        let light = UIAction(title: "Stabiliser light", state: stabilizer == .light ? .on : .off) { [weak self] _ in
            self?.onStabilizer?(.light)
        }
        let strong = UIAction(title: "Stabiliser strong", state: stabilizer == .strong ? .on : .off) { [weak self] _ in
            self?.onStabilizer?(.strong)
        }
        let finger = UIAction(title: "Finger draws", state: fingerDraws ? .on : .off) { [weak self] _ in
            guard let self else { return }
            self.onFingerDrawsMenu?(!self.fingerDraws)
        }
        let latency = UIAction(title: "Latency HUD", state: showLatency ? .on : .off) { [weak self] _ in
            guard let self else { return }
            self.onLatency?(!self.showLatency)
        }
        return UIMenu(title: "Pen", children: [fountain, ball, off, light, strong, finger, latency])
    }
}
