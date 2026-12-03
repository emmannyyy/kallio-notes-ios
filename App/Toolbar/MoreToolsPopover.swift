import UIKit

/// Popover behind the toolbar's More tools button (matches `MoreTools` in `xournal-web/src/ui/Toolbar.tsx`).
final class MoreToolsPopover: UIView {
    var onTool: ((CanvasTool) -> Void)?
    var onRuler: (() -> Void)?
    var onLatex: (() -> Void)?
    /// Tape tool options: false = Add tape, true = Remove tape.
    var onTapeErase: ((Bool) -> Void)?

    private let laserButton = UIButton(type: .system)
    private let latexButton = UIButton(type: .system)
    private let rulerButton = UIButton(type: .system)
    private let readButton = UIButton(type: .system)
    private let tapeButton = UIButton(type: .system)
    private let tapeAddButton = UIButton(type: .system)
    private let tapeRemoveButton = UIButton(type: .system)
    private var tapeErase = false
    private var rulerOn = false
    private var activeTool: CanvasTool = .pen
    /// #82: toolbar controls folded in here when the window is too narrow for one row.
    private(set) var overflowTools: [CanvasTool] = []
    private var overflowButtons: [CanvasTool: UIButton] = [:]
    private var hostedHistory: (undo: UIView, redo: UIView)?
    private var hostedPage: UIView?
    private var hostedCloud: UIView?
    private let divider = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 1).cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        isHidden = true
        accessibilityLabel = "More tools menu"

        // UI_SPEC §5: LaTeX, Laser pointer and Ruler live behind More tools.
        row(latexButton, image: ToolbarIcon.latex, title: "LaTeX formula", identifier: "more-latex", action: #selector(latexTapped))
        row(laserButton, image: ToolbarIcon.laser, title: "Laser pointer", identifier: "tool-laser", action: #selector(laserTapped))
        row(tapeButton, image: ToolbarIcon.tape, title: "Tape", identifier: "tool-tape", action: #selector(tapeTapped))
        row(readButton, image: ToolbarIcon.read, title: "Read", identifier: "tool-read", action: #selector(readTapped))
        option(tapeAddButton, title: "Add tape", identifier: "tape-add", action: #selector(tapeAddTapped))
        option(tapeRemoveButton, title: "Remove tape", identifier: "tape-remove", action: #selector(tapeRemoveTapped))
        row(rulerButton, image: ToolbarIcon.ruler, title: "Ruler", identifier: "tool-ruler", action: #selector(rulerTapped))
        rulerButton.accessibilityValue = "off"
        divider.backgroundColor = BarChrome.line
        divider.isHidden = true
        addSubview(divider)
        reflect(tool: .pen)
    }

    /// Folds toolbar controls into this popover (#82). Tools get their own rows (same order as the
    /// bar); Undo/Redo, the page jump and the cloud chip are the toolbar's own views, moved here
    /// so their state and accessibility identifiers stay the same.
    func setOverflow(tools: [CanvasTool], history: (undo: UIView, redo: UIView)?, page: UIView?, cloud: UIView?) {
        overflowTools = tools
        for (tool, button) in overflowButtons where !tools.contains(tool) {
            button.isHidden = true
        }
        for tool in tools {
            let button = overflowButtons[tool] ?? makeOverflowButton(tool)
            button.isHidden = false
        }
        hostedHistory = history
        hostedPage = page
        hostedCloud = cloud
        for view in [history?.undo, history?.redo, page, cloud].compactMap({ $0 }) where view.superview !== self {
            view.removeFromSuperview()
            addSubview(view)
        }
        divider.isHidden = !hasOverflow
        reflect(tool: activeTool)
        setNeedsLayout()
    }

    var hasOverflow: Bool {
        !overflowTools.isEmpty || hostedHistory != nil || hostedPage != nil || hostedCloud != nil
    }

    private func makeOverflowButton(_ tool: CanvasTool) -> UIButton {
        let button = UIButton(type: .system)
        let (image, title): (UIImage, String) = {
            switch tool {
            case .highlighter: return (ToolbarIcon.highlighter, "Highlighter")
            case .eraser: return (ToolbarIcon.eraser, "Eraser")
            case .shape: return (ToolbarIcon.shapes, "Shapes")
            case .text: return (ToolbarIcon.text, "Text")
            case .select: return (ToolbarIcon.select, "Select")
            default: return (ToolbarIcon.pen, "Pen")
            }
        }()
        row(button, image: image, title: title, identifier: "more-tool-\(tool.rawValue)", action: #selector(overflowToolTapped(_:)))
        button.tag = Self.foldable.firstIndex(of: tool) ?? 0
        overflowButtons[tool] = button
        return button
    }

    /// Tools that may fold into this popover, in toolbar order.
    static let foldable: [CanvasTool] = [.pen, .highlighter, .eraser, .shape, .text, .select]

    @objc private func overflowToolTapped(_ sender: UIButton) {
        guard Self.foldable.indices.contains(sender.tag) else { return }
        onTool?(Self.foldable[sender.tag])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func row(_ button: UIButton, image: UIImage, title: String, identifier: String, action: Selector) {
        var config = UIButton.Configuration.plain()
        config.image = image
        config.title = title
        config.imagePadding = 10
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 15, weight: .semibold)
            return out
        }
        button.configuration = config
        button.contentHorizontalAlignment = .leading
        button.accessibilityLabel = title
        button.accessibilityIdentifier = identifier
        button.addTarget(self, action: action, for: .touchUpInside)
        addSubview(button)
    }

    /// A small segmented-style option under the Tape row (web "Tape options": Add tape / Remove tape).
    private func option(_ button: UIButton, title: String, identifier: String, action: Selector) {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.titleLineBreakMode = .byClipping
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 13, weight: .semibold)
            return out
        }
        button.configuration = config
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.accessibilityLabel = title
        button.accessibilityIdentifier = identifier
        button.addTarget(self, action: action, for: .touchUpInside)
        button.isHidden = true
        addSubview(button)
    }

    func reflect(tapeErase on: Bool) {
        tapeErase = on
        for (button, active) in [(tapeAddButton, !on), (tapeRemoveButton, on)] {
            BarChrome.chip(button, on: active)
            button.configuration?.baseForegroundColor = active ? BarChrome.onAccent : BarChrome.ink
            button.accessibilityValue = active ? "on" : "off"
        }
    }

    func reflect(ruler on: Bool) {
        rulerOn = on
        BarChrome.chip(rulerButton, on: on)
        rulerButton.configuration?.baseForegroundColor = on ? BarChrome.onAccent : BarChrome.ink
        rulerButton.accessibilityValue = on ? "on" : "off"
    }

    func reflect(tool: CanvasTool) {
        activeTool = tool
        let on = tool == .laser
        BarChrome.chip(laserButton, on: on)
        laserButton.configuration?.baseForegroundColor = on ? BarChrome.onAccent : BarChrome.ink
        laserButton.accessibilityValue = on ? "selected" : nil
        let tapeOn = tool == .tape
        BarChrome.chip(tapeButton, on: tapeOn)
        tapeButton.configuration?.baseForegroundColor = tapeOn ? BarChrome.onAccent : BarChrome.ink
        tapeButton.accessibilityValue = tapeOn ? "selected" : nil
        tapeAddButton.isHidden = !tapeOn
        tapeRemoveButton.isHidden = !tapeOn
        reflect(tapeErase: tapeErase)
        superview?.setNeedsLayout()
        let readOn = tool == .read
        BarChrome.chip(readButton, on: readOn)
        readButton.configuration?.baseForegroundColor = readOn ? BarChrome.onAccent : BarChrome.ink
        readButton.accessibilityValue = readOn ? "selected" : nil
        for (item, button) in overflowButtons {
            let on = item == tool
            BarChrome.chip(button, on: on)
            button.configuration?.baseForegroundColor = on ? BarChrome.onAccent : BarChrome.ink
            button.accessibilityValue = on ? "selected" : nil
        }
        let latexOn = tool == .latex
        BarChrome.chip(latexButton, on: latexOn)
        latexButton.configuration?.baseForegroundColor = latexOn ? BarChrome.onAccent : BarChrome.ink
        reflect(ruler: rulerOn)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let rows = CGFloat(rowButtons.count + overflowTools.count)
            + (hostedHistory == nil ? 0 : 1) + (hostedPage == nil ? 0 : 1) + (hostedCloud == nil ? 0 : 1)
        let options: CGFloat = activeTool == .tape ? 44 : 0
        let rule: CGFloat = hasOverflow ? 9 : 0
        return CGSize(width: 212, height: 16 + rows * 44 + (rows - 1) * 4 + options + rule)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var y: CGFloat = 8
        let inner = bounds.width - 16
        if let history = hostedHistory {
            let half = (inner - 4) / 2
            history.undo.frame = CGRect(x: 8, y: y, width: half, height: 44)
            history.redo.frame = CGRect(x: 12 + half, y: y, width: half, height: 44)
            y += 48
        }
        for tool in Self.foldable where overflowTools.contains(tool) {
            overflowButtons[tool]?.frame = CGRect(x: 8, y: y, width: inner, height: 44)
            y += 48
        }
        if let page = hostedPage {
            page.frame = CGRect(x: 16, y: y, width: inner - 8, height: 44)
            y += 48
        }
        if let cloud = hostedCloud {
            cloud.frame = CGRect(x: 8, y: y, width: inner, height: 44)
            y += 48
        }
        if hasOverflow {
            divider.frame = CGRect(x: 12, y: y, width: bounds.width - 24, height: 1)
            y += 9
        }
        for button in rowButtons {
            button.frame = CGRect(x: 8, y: y, width: bounds.width - 16, height: 44)
            y += 48
            if button === tapeButton, activeTool == .tape {
                let half = (bounds.width - 16 - 4) / 2
                tapeAddButton.frame = CGRect(x: 8, y: y, width: half, height: 38)
                tapeRemoveButton.frame = CGRect(x: 12 + half, y: y, width: half, height: 38)
                y += 44
            }
        }
    }

    private var rowButtons: [UIButton] { [latexButton, laserButton, tapeButton, readButton, rulerButton] }

    @objc private func latexTapped() { onLatex?() }
    @objc private func readTapped() { onTool?(.read) }
    @objc private func tapeTapped() { onTool?(.tape) }
    @objc private func tapeAddTapped() { onTapeErase?(false) }
    @objc private func tapeRemoveTapped() { onTapeErase?(true) }
    @objc private func rulerTapped() { onRuler?() }

    @objc private func laserTapped() {
        onTool?(.laser)
    }
}
