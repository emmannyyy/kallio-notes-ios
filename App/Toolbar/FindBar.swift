import UIKit

/// Find in the document (web `src/ui/FindBar.tsx`): a field, the "1 of 3" status, previous /
/// next, the results list toggle and close. Return steps to the next match, Shift+Return to the
/// previous one; with the list open, the up and down arrows move between pages.
final class FindBar: UIView, UITextFieldDelegate {
    var onQuery: ((String) -> Void)?
    var onStep: ((Int) -> Void)?
    var onClose: (() -> Void)?
    var onToggleResults: (() -> Void)?
    /// Up (-1) or down (1) arrow while the results list is open.
    var onMoveRow: ((Int) -> Void)?
    private(set) var resultsOpen = false

    let field = UITextField()
    private let status = UILabel()
    private let hint = UILabel()
    private let previousButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let resultsButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (bar: FindBar, _: UITraitCollection) in
            let line = BarChrome.line.resolvedColor(with: bar.traitCollection).cgColor
            bar.layer.borderColor = line
            bar.field.layer.borderColor = line
        }
        backgroundColor = BarChrome.bar
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        layer.shadowColor = BarChrome.shadow.cgColor
        layer.shadowOpacity = 1
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 6)
        accessibilityIdentifier = "find-bar"
        isHidden = true

        field.placeholder = "Find"
        field.accessibilityLabel = "Find in document"
        field.accessibilityIdentifier = "find-field"
        field.borderStyle = .none
        field.backgroundColor = BarChrome.pop
        field.textColor = BarChrome.ink
        field.font = .systemFont(ofSize: 15)
        field.layer.cornerRadius = 8
        field.layer.borderWidth = 1
        field.layer.borderColor = BarChrome.line.cgColor
        let magnifier = UIImageView(image: ToolbarIcon.search)
        magnifier.tintColor = BarChrome.muted
        magnifier.contentMode = .center
        magnifier.frame = CGRect(x: 0, y: 0, width: 32, height: 22)
        field.leftView = magnifier
        field.leftViewMode = .always
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.delegate = self
        field.addTarget(self, action: #selector(changed), for: .editingChanged)
        addSubview(field)

        status.font = .systemFont(ofSize: 13)
        status.textColor = BarChrome.muted
        status.textAlignment = .center
        status.accessibilityIdentifier = "find-status"
        status.adjustsFontSizeToFitWidth = true
        status.minimumScaleFactor = 0.8
        addSubview(status)

        hint.font = .systemFont(ofSize: 12)
        hint.textColor = BarChrome.muted
        hint.numberOfLines = 2
        hint.accessibilityIdentifier = "find-hint"
        addSubview(hint)

        for (button, image, label, id, action) in [
            (previousButton, ToolbarIcon.chevronUp, "Previous match", "find-previous", #selector(previousTapped)),
            (nextButton, ToolbarIcon.chevronDown, "Next match", "find-next", #selector(nextTapped)),
            (resultsButton, ToolbarIcon.resultList, "Results", "find-results-toggle", #selector(resultsTapped)),
            (closeButton, ToolbarIcon.close, "Close find", "find-close", #selector(closeTapped)),
        ] {
            button.setImage(image, for: .normal)
            button.accessibilityLabel = label
            button.accessibilityIdentifier = id
            BarChrome.chip(button, on: false)
            button.backgroundColor = .clear
            button.addTarget(self, action: action, for: .touchUpInside)
            addSubview(button)
        }
        setStatus("", hint: "", canStep: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }


    var query: String { field.text ?? "" }

    func setStatus(_ text: String, hint hintText: String, canStep: Bool) {
        status.text = text
        status.accessibilityLabel = text.isEmpty ? "No search" : text
        hint.text = hintText
        hint.isHidden = hintText.isEmpty
        previousButton.isEnabled = canStep
        nextButton.isEnabled = canStep
        previousButton.alpha = canStep ? 1 : 0.4
        nextButton.alpha = canStep ? 1 : 0.4
        superview?.setNeedsLayout()
    }

    func setResultsOpen(_ open: Bool) {
        resultsOpen = open
        resultsButton.backgroundColor = open ? BarChrome.accent : .clear
        resultsButton.tintColor = open ? BarChrome.onAccent : BarChrome.ink
        resultsButton.accessibilityTraits = open ? [.button, .selected] : .button
    }

    /// Focus the field and select what is in it (each Cmd+F, like web).
    func focusAndSelect() {
        field.becomeFirstResponder()
        field.selectAll(nil)
    }

    private static let rowHeight: CGFloat = 46
    private static let secondRowHeight: CGFloat = 38
    /// Below this width the status and the step buttons move to a second row.
    private static let oneRowWidth: CGFloat = 360

    /// 320–420 pt; in a window under 500 pt wide, the width less 16 pt gutters (spec §4.3).
    static func width(in available: CGFloat) -> CGFloat {
        available < 500 ? max(0, available - 32) : min(420, max(320, available - 24))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = Self.width(in: size.width)
        let rows = Self.rowHeight + (width < Self.oneRowWidth ? Self.secondRowHeight : 0)
        let hintHeight: CGFloat = hint.isHidden ? 0 : 34
        return CGSize(width: width, height: rows + hintHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = 6
        let button: CGFloat = 36
        let statusWidth: CGFloat = 64
        let rowH = Self.rowHeight - pad * 2
        let twoRows = bounds.width < Self.oneRowWidth
        let rowY = twoRows ? Self.rowHeight - 4 : pad
        let buttonHeight = rowH
        var x = bounds.width - pad - button
        closeButton.frame = CGRect(x: x, y: pad, width: button, height: rowH)
        if twoRows {
            field.frame = CGRect(x: pad, y: pad, width: max(80, x - pad - 4), height: rowH)
            x = bounds.width - pad - button
        } else {
            x -= button + 2
        }
        resultsButton.frame = CGRect(x: x, y: rowY, width: button, height: buttonHeight)
        x -= button + 2
        nextButton.frame = CGRect(x: x, y: rowY, width: button, height: buttonHeight)
        x -= button + 2
        previousButton.frame = CGRect(x: x, y: rowY, width: button, height: buttonHeight)
        if twoRows {
            status.textAlignment = .left
            status.frame = CGRect(x: pad + 8, y: rowY, width: max(0, x - pad - 12), height: buttonHeight)
        } else {
            status.textAlignment = .center
            x -= statusWidth + 2
            status.frame = CGRect(x: x, y: rowY, width: statusWidth, height: buttonHeight)
            field.frame = CGRect(x: pad, y: pad, width: max(80, x - pad - 2), height: rowH)
        }
        let rows = Self.rowHeight + (twoRows ? Self.secondRowHeight : 0)
        hint.frame = CGRect(x: pad + 4, y: rows - 4, width: bounds.width - pad * 2 - 8, height: 32)
    }

    // MARK: - Actions

    @objc private func changed() { onQuery?(query) }
    @objc private func previousTapped() { onStep?(-1) }
    @objc private func nextTapped() { onStep?(1) }
    @objc private func closeTapped() { onClose?() }
    @objc private func resultsTapped() { onToggleResults?() }
    @objc private func upPressed() { onMoveRow?(-1) }
    @objc private func downPressed() { onMoveRow?(1) }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        onStep?(1)
        return false
    }

    override var keyCommands: [UIKeyCommand]? {
        let back = UIKeyCommand(title: "Previous match", action: #selector(previousTapped), input: "\r", modifierFlags: .shift)
        back.wantsPriorityOverSystemBehavior = true
        let close = UIKeyCommand(title: "Close find", action: #selector(closeTapped), input: UIKeyCommand.inputEscape)
        close.wantsPriorityOverSystemBehavior = true
        guard resultsOpen else { return [back, close] }
        let up = UIKeyCommand(title: "Previous result", action: #selector(upPressed), input: UIKeyCommand.inputUpArrow)
        up.wantsPriorityOverSystemBehavior = true
        let down = UIKeyCommand(title: "Next result", action: #selector(downPressed), input: UIKeyCommand.inputDownArrow)
        down.wantsPriorityOverSystemBehavior = true
        return [back, close, up, down]
    }
}
