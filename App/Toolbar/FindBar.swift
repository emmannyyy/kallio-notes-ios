import UIKit

/// Find in the document (web `src/ui/FindBar.tsx`): a field, the "1 of 3" status, previous /
/// next and close. Return steps to the next match, Shift+Return to the previous one.
final class FindBar: UIView, UITextFieldDelegate {
    var onQuery: ((String) -> Void)?
    var onStep: ((Int) -> Void)?
    var onClose: (() -> Void)?

    let field = UITextField()
    private let status = UILabel()
    private let hint = UILabel()
    private let previousButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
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
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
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

    /// Focus the field and select what is in it (each Cmd+F, like web).
    func focusAndSelect() {
        field.becomeFirstResponder()
        field.selectAll(nil)
    }

    private static let rowHeight: CGFloat = 46

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = min(420, max(280, size.width - 24))
        let hintHeight: CGFloat = hint.isHidden ? 0 : 34
        return CGSize(width: width, height: Self.rowHeight + hintHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = 6
        let button: CGFloat = 36
        let statusWidth: CGFloat = 76
        let rowY = pad
        let rowH = Self.rowHeight - pad * 2
        var x = bounds.width - pad - button
        closeButton.frame = CGRect(x: x, y: rowY, width: button, height: rowH)
        x -= button + 2
        nextButton.frame = CGRect(x: x, y: rowY, width: button, height: rowH)
        x -= button + 2
        previousButton.frame = CGRect(x: x, y: rowY, width: button, height: rowH)
        x -= statusWidth + 4
        status.frame = CGRect(x: x, y: rowY, width: statusWidth, height: rowH)
        field.frame = CGRect(x: pad, y: rowY, width: max(80, x - pad - 4), height: rowH)
        hint.frame = CGRect(x: pad + 4, y: Self.rowHeight - 4, width: bounds.width - pad * 2 - 8, height: 32)
    }

    // MARK: - Actions

    @objc private func changed() { onQuery?(query) }
    @objc private func previousTapped() { onStep?(-1) }
    @objc private func nextTapped() { onStep?(1) }
    @objc private func closeTapped() { onClose?() }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        onStep?(1)
        return false
    }

    override var keyCommands: [UIKeyCommand]? {
        let back = UIKeyCommand(title: "Previous match", action: #selector(previousTapped), input: "\r", modifierFlags: .shift)
        back.wantsPriorityOverSystemBehavior = true
        let close = UIKeyCommand(title: "Close find", action: #selector(closeTapped), input: UIKeyCommand.inputEscape)
        close.wantsPriorityOverSystemBehavior = true
        return [back, close]
    }
}
