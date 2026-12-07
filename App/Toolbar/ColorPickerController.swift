import UIKit
import XoppCore

/// CLR-01: any colour, by saturation/brightness and hue or by typing a hex code. A card over a
/// dimmed editor, so it looks the same at every window width. Done applies, Cancel / Escape /
/// a tap outside keeps the old colour. There is no opacity control: the tool fixes the opacity
/// of pen, highlighter and text when the file is saved.
final class ColorPickerController: UIViewController, UITextFieldDelegate {
    private let initial: Rgba
    private var color: Rgba
    /// Kept apart from `color`, so the hue survives a trip through black, white or grey.
    private var hsv: Hsv
    private var onDone: ((Rgba) -> Void)?
    private var onClose: (() -> Void)?

    private let card = UIView()
    private let square = SaturationBrightnessSquare()
    private let hue = HueBar()
    private let oldSwatch = UIView()
    private let newSwatch = UIView()
    private let field = UITextField()
    private let message = UILabel()
    private let cancelButton = UIButton(type: .system)
    private let doneButton = UIButton(type: .system)

    init(color: Rgba, onDone: @escaping (Rgba) -> Void, onClose: @escaping () -> Void) {
        initial = opaque(color)
        self.color = opaque(color)
        hsv = rgbToHsv(color)
        self.onDone = onDone
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Presents over the screen that holds `view`. Focus goes back to whatever had it (an open
    /// text box, the canvas); `onClose` runs after that, for callers with nothing to restore.
    static func present(
        from view: UIView,
        color: Rgba,
        onDone: @escaping (Rgba) -> Void,
        onClose: @escaping () -> Void = {}
    ) {
        var responder: UIResponder? = view
        while let current = responder, !(current is UIViewController) { responder = current.next }
        guard let host = responder as? UIViewController, host.presentedViewController == nil else { return }
        let focused = view.window?.deepestFirstResponder()
        let picker = ColorPickerController(color: color, onDone: onDone) {
            focused?.becomeFirstResponder()
            onClose()
        }
        host.present(picker, animated: true)
    }

    // MARK: - View

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityViewIsModal = true
        let scrim = UIControl()
        scrim.backgroundColor = UIColor(white: 0, alpha: 0.25)
        scrim.isAccessibilityElement = false
        scrim.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        scrim.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrim)

        card.backgroundColor = BarChrome.pop
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.25
        card.layer.shadowRadius = 20
        card.layer.shadowOffset = CGSize(width: 0, height: 8)
        card.accessibilityIdentifier = "color-picker"
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let title = UILabel()
        title.text = "Custom colour"
        title.textColor = BarChrome.ink
        scale(title, size: 17, weight: .semibold)
        title.accessibilityTraits = .header

        square.accessibilityIdentifier = "color-square"
        square.addTarget(self, action: #selector(squareChanged), for: .valueChanged)
        hue.accessibilityIdentifier = "color-hue"
        hue.addTarget(self, action: #selector(hueChanged), for: .valueChanged)

        let compare = UIStackView(arrangedSubviews: [oldSwatch, newSwatch])
        compare.distribution = .fillEqually
        compare.layer.cornerRadius = 10
        compare.layer.borderWidth = 1
        compare.layer.borderColor = UIColor(white: 0.5, alpha: 0.5).cgColor
        compare.clipsToBounds = true
        oldSwatch.backgroundColor = BarChrome.uiColor(initial)
        for (swatch, identifier) in [(oldSwatch, "color-old"), (newSwatch, "color-new")] {
            swatch.isAccessibilityElement = true
            swatch.accessibilityIdentifier = identifier
        }
        oldSwatch.accessibilityLabel = "Old colour \(colorToHex(initial))"

        field.delegate = self
        field.accessibilityLabel = "Hex colour code"
        field.accessibilityIdentifier = "color-hex"
        field.borderStyle = .roundedRect
        field.backgroundColor = BarChrome.chip
        field.textColor = BarChrome.ink
        field.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .monospacedSystemFont(ofSize: 17, weight: .regular), maximumPointSize: 28)
        field.adjustsFontForContentSizeCategory = true
        field.keyboardType = .asciiCapable
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.inlinePredictionType = .no
        field.returnKeyType = .done
        field.addTarget(self, action: #selector(hexChanged), for: .editingChanged)

        let values = UIStackView(arrangedSubviews: [compare, field])
        values.spacing = 10

        message.textColor = BarChrome.muted
        message.numberOfLines = 0
        message.accessibilityIdentifier = "color-hex-message"
        scale(message, size: 13, weight: .regular)
        message.isHidden = true

        button(cancelButton, "Cancel", "color-picker-cancel", fill: BarChrome.chip, text: BarChrome.ink)
        button(doneButton, "Done", "color-picker-done", fill: BarChrome.accent, text: BarChrome.onAccent)
        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        doneButton.addTarget(self, action: #selector(done), for: .touchUpInside)
        let buttons = UIStackView(arrangedSubviews: [cancelButton, doneButton])
        buttons.spacing = 8
        buttons.distribution = .fillEqually

        let stack = UIStackView(arrangedSubviews: [title, square, hue, values, message, buttons])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.delaysContentTouches = false
        scroll.addSubview(stack)
        card.addSubview(scroll)

        // The card sits below the toolbar, moves up when the keyboard needs the room, and only
        // then lets its content scroll.
        let preferredTop = card.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 112)
        preferredTop.priority = .defaultLow
        let fullHeight = scroll.heightAnchor.constraint(equalTo: stack.heightAnchor)
        fullHeight.priority = .defaultHigh
        let preferredWidth = card.widthAnchor.constraint(equalToConstant: 320)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrim.topAnchor.constraint(equalTo: view.topAnchor),
            scrim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            preferredWidth,
            card.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -16),
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            preferredTop,
            card.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            card.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            fullHeight,
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            square.heightAnchor.constraint(equalToConstant: 160),
            hue.heightAnchor.constraint(equalToConstant: 32),
            compare.widthAnchor.constraint(equalToConstant: 88),
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            buttons.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        show(writeField: true)
    }

    private func scale(_ label: UILabel, size: CGFloat, weight: UIFont.Weight) {
        label.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .systemFont(ofSize: size, weight: weight), maximumPointSize: size * 1.6)
        label.adjustsFontForContentSizeCategory = true
    }

    private func button(_ button: UIButton, _ title: String, _ identifier: String, fill: UIColor, text: UIColor) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(text, for: .normal)
        button.setTitleColor(text.withAlphaComponent(0.4), for: .disabled)
        button.backgroundColor = fill
        button.layer.cornerRadius = 10
        button.accessibilityIdentifier = identifier
        if let label = button.titleLabel { scale(label, size: 15, weight: .semibold) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // So Escape reaches this screen even before the hex field is tapped.
        becomeFirstResponder()
    }

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancel))
        escape.wantsPriorityOverSystemBehavior = true
        #if DEBUG
        return [escape] + EditorKeyCommands.debugSystemKeyCommands()
        #else
        return [escape]
        #endif
    }

    override func accessibilityPerformEscape() -> Bool {
        cancel()
        return true
    }

    // MARK: - Changes

    /// Pushes `color` / `hsv` into the controls. `writeField` is false while the user types.
    private func show(writeField: Bool) {
        square.set(hsv)
        hue.set(hsv.h)
        newSwatch.backgroundColor = BarChrome.uiColor(color)
        newSwatch.accessibilityLabel = "New colour \(colorToHex(color))"
        if writeField {
            field.text = colorToHex(color)
            setMessage(nil, valid: true)
        }
    }

    private func setMessage(_ text: String?, valid: Bool) {
        message.text = text
        message.isHidden = text == nil
        message.textColor = valid ? BarChrome.muted : .systemRed
        doneButton.isEnabled = valid
        doneButton.alpha = valid ? 1 : 0.5
    }

    @objc private func squareChanged() {
        hsv.s = square.saturation
        hsv.v = square.brightness
        color = hsvToRgb(hsv)
        show(writeField: true)
    }

    @objc private func hueChanged() {
        hsv.h = hue.hue
        color = hsvToRgb(hsv)
        show(writeField: true)
    }

    @objc private func hexChanged() {
        guard let input = parseHexInput(field.text ?? "") else {
            setMessage("Use a code like #12ab9f.", valid: false)
            return
        }
        color = input.color
        var next = rgbToHsv(color)
        if next.s == 0 || next.v == 0 { next.h = hsv.h }
        hsv = next
        show(writeField: false)
        setMessage(input.ignoredAlpha ? "The tool sets the opacity." : nil, valid: true)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        // Typing replaces the whole code.
        DispatchQueue.main.async { textField.selectAll(nil) }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if doneButton.isEnabled { done() }
        return false
    }

    @objc private func cancel() {
        close(applying: nil)
    }

    @objc private func done() {
        close(applying: color)
    }

    private func close(applying picked: Rgba?) {
        guard let onClose else { return }
        let apply = onDone
        self.onClose = nil
        onDone = nil
        field.resignFirstResponder()
        dismiss(animated: true) {
            if let picked {
                RecentColors.note(picked)
                apply?(picked)
            }
            onClose()
        }
    }

    #if DEBUG
    /// Screenshot harness: type a code as the user would.
    func debugType(_ text: String) {
        loadViewIfNeeded()
        field.text = text
        hexChanged()
    }
    #endif
}

/// Saturation left to right, brightness bottom to top, for the current hue.
private final class SaturationBrightnessSquare: UIControl {
    private(set) var saturation = 0.0
    private(set) var brightness = 0.0
    private let white = CAGradientLayer()
    private let black = CAGradientLayer()
    private let knob = ColorKnob()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 10
        white.colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        white.startPoint = CGPoint(x: 0, y: 0.5)
        white.endPoint = CGPoint(x: 1, y: 0.5)
        black.colors = [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.cgColor]
        for gradient in [white, black] {
            gradient.cornerRadius = 10
            layer.addSublayer(gradient)
        }
        addSubview(knob)
        isAccessibilityElement = true
        accessibilityLabel = "Saturation and brightness"
        accessibilityTraits = .adjustable
        accessibilityHint = "Swipe up or down for brightness. Use the actions for saturation."
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "More saturated") { [weak self] _ in self?.nudge(0.1, 0) ?? false },
            UIAccessibilityCustomAction(name: "Less saturated") { [weak self] _ in self?.nudge(-0.1, 0) ?? false },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func set(_ hsv: Hsv) {
        saturation = hsv.s
        brightness = hsv.v
        backgroundColor = BarChrome.uiColor(hsvToRgb(Hsv(h: hsv.h, s: 1, v: 1)))
        knob.backgroundColor = BarChrome.uiColor(hsvToRgb(hsv))
        accessibilityValue = "Saturation \(Int((saturation * 100).rounded())) percent, "
            + "brightness \(Int((brightness * 100).rounded())) percent"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        white.frame = bounds
        black.frame = bounds
        CATransaction.commit()
        knob.center = CGPoint(x: bounds.width * saturation, y: bounds.height * (1 - brightness))
        bringSubviewToFront(knob)
    }

    private func follow(_ touch: UITouch) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let point = touch.location(in: self)
        saturation = min(1, max(0, point.x / bounds.width))
        brightness = min(1, max(0, 1 - point.y / bounds.height))
        sendActions(for: .valueChanged)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        follow(touch)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        follow(touch)
        return true
    }

    @discardableResult
    private func nudge(_ moreSaturation: Double, _ moreBrightness: Double) -> Bool {
        saturation = min(1, max(0, saturation + moreSaturation))
        brightness = min(1, max(0, brightness + moreBrightness))
        sendActions(for: .valueChanged)
        return true
    }

    override func accessibilityIncrement() { nudge(0, 0.1) }
    override func accessibilityDecrement() { nudge(0, -0.1) }
}

private final class HueBar: UIControl {
    private(set) var hue = 0.0
    private let gradient = CAGradientLayer()
    private let knob = ColorKnob()

    override init(frame: CGRect) {
        super.init(frame: frame)
        gradient.colors = stride(from: 0.0, through: 360, by: 60).map {
            BarChrome.uiColor(hsvToRgb(Hsv(h: $0, s: 1, v: 1))).cgColor
        }
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.cornerRadius = 8
        layer.addSublayer(gradient)
        addSubview(knob)
        isAccessibilityElement = true
        accessibilityLabel = "Hue"
        accessibilityTraits = .adjustable
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func set(_ value: Double) {
        hue = value
        knob.backgroundColor = BarChrome.uiColor(hsvToRgb(Hsv(h: value, s: 1, v: 1)))
        accessibilityValue = "\(Int(value.rounded())) degrees"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds.insetBy(dx: 0, dy: 6)
        CATransaction.commit()
        knob.center = CGPoint(x: bounds.width * hue / 360, y: bounds.midY)
        bringSubviewToFront(knob)
    }

    private func follow(_ touch: UITouch) {
        guard bounds.width > 0 else { return }
        // The right end stays just short of 360, which would read as 0 and jump the knob left.
        hue = min(359.9, max(0, touch.location(in: self).x / bounds.width * 360))
        sendActions(for: .valueChanged)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        follow(touch)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        follow(touch)
        return true
    }

    private func nudge(_ degrees: Double) {
        hue = min(359.9, max(0, hue + degrees))
        sendActions(for: .valueChanged)
    }

    override func accessibilityIncrement() { nudge(10) }
    override func accessibilityDecrement() { nudge(-10) }
}

private final class ColorKnob: UIView {
    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 24, height: 24))
        isUserInteractionEnabled = false
        layer.cornerRadius = 12
        layer.borderWidth = 3
        layer.borderColor = UIColor.white.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowRadius = 2
        layer.shadowOffset = .zero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
