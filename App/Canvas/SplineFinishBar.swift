import UIKit

/// Floating pill shown while a spline is being built from taps: ✓ Done keeps the curve, ✕ cancels it.
/// The touch-only way out on an iPad without a keyboard (double-tap and tapping the last point also finish).
final class SplineFinishBar: UIView {
    var onDone: (() -> Void)?
    var onCancel: (() -> Void)?

    private let doneButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let hint = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (bar: SplineFinishBar, _: UITraitCollection) in
            bar.layer.borderColor = BarChrome.line.resolvedColor(with: bar.traitCollection).cgColor
        }
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 22
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)

        hint.text = "Tap to add points"
        hint.font = .systemFont(ofSize: 13, weight: .medium)
        hint.textColor = BarChrome.muted
        hint.isAccessibilityElement = false

        var done = UIButton.Configuration.filled()
        done.title = "Done"
        done.image = ToolbarIcon.check
        done.imagePadding = 6
        done.baseBackgroundColor = BarChrome.accent
        done.baseForegroundColor = .white
        done.cornerStyle = .capsule
        done.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var attrs = attrs
            attrs.font = .systemFont(ofSize: 15, weight: .semibold)
            return attrs
        }
        doneButton.configuration = done
        doneButton.accessibilityIdentifier = "spline-done"
        doneButton.accessibilityLabel = "Finish curve"
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)

        var cancel = UIButton.Configuration.plain()
        cancel.image = ToolbarIcon.close
        cancel.baseForegroundColor = BarChrome.ink
        cancelButton.configuration = cancel
        cancelButton.accessibilityIdentifier = "spline-cancel"
        cancelButton.accessibilityLabel = "Cancel curve"
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        addSubview(hint)
        addSubview(cancelButton)
        addSubview(doneButton)
        accessibilityIdentifier = "spline-bar"
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// "Done" is drawn 36 pt tall: the bar above and below it still counts.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        snappingToControl(point, hit: super.hitTest(point, with: event))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let hintWidth = hint.intrinsicContentSize.width
        return CGSize(width: 16 + hintWidth + 8 + 44 + 4 + 96 + 6, height: 44)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        hint.frame = CGRect(x: 16, y: 0, width: hint.intrinsicContentSize.width, height: h)
        doneButton.frame = CGRect(x: bounds.width - 6 - 96, y: 4, width: 96, height: h - 8)
        cancelButton.frame = CGRect(x: doneButton.frame.minX - 4 - 44, y: 0, width: 44, height: h)
    }


    @objc private func doneTapped() { onDone?() }
    @objc private func cancelTapped() { onCancel?() }
}
