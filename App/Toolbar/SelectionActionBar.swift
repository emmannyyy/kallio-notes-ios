import UIKit

/// Copy, cut, paste, duplicate, rotate, recolour, and delete. Sits above the selection,
/// the same row the web draws as `.selection-actions`.
final class SelectionActionBar: UIView {
    var onCopy: (() -> Void)?
    var onCut: (() -> Void)?
    var onPaste: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onRotate: (() -> Void)?
    var onRecolour: (() -> Void)?
    var onDelete: (() -> Void)?
    /// SHP-12: Points ↔ Box for a single editable shape.
    var onEditPoints: (() -> Void)?

    private var buttons: [UIButton] = []
    private let editPoints = UIButton(type: .system)

    var editPointsHidden: Bool { editPoints.isHidden }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.bar
        layer.cornerRadius = 10
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 6)
        accessibilityIdentifier = "selection-actions"
        isHidden = true
        buttons = [
            make("Copy", "selection-copy", #selector(copyTapped)),
            make("Cut", "selection-cut", #selector(cutTapped)),
            make("Paste", "selection-paste", #selector(pasteTapped)),
            make("Duplicate", "selection-duplicate", #selector(duplicateTapped)),
            make("90°", "selection-rotate", #selector(rotateTapped)),
            make("Recolour", "selection-recolour", #selector(recolourTapped)),
            make("Delete", "selection-delete", #selector(deleteTapped)),
        ]
        buttons[4].accessibilityLabel = "Rotate 90°"
        // "Edit points" (web `EditPointsIcon`): shown only for one editable shape; on = accent chip.
        editPoints.setImage(ToolbarIcon.editPoints, for: .normal)
        editPoints.setTitle(" Points", for: .normal)
        editPoints.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        editPoints.accessibilityIdentifier = "selection-edit-points"
        editPoints.accessibilityLabel = "Edit points"
        editPoints.addTarget(self, action: #selector(editPointsTapped), for: .touchUpInside)
        editPoints.isHidden = true
        buttons.insert(editPoints, at: 4)
        for button in buttons { addSubview(button) }
    }

    func setEditPoints(visible: Bool, active: Bool) {
        let changed = editPoints.isHidden == visible
        editPoints.isHidden = !visible
        BarChrome.chip(editPoints, on: active)
        if !active { editPoints.backgroundColor = .clear }
        editPoints.setTitleColor(active ? BarChrome.onAccent : BarChrome.ink, for: .normal)
        editPoints.accessibilityValue = active ? "on" : "off"
        editPoints.accessibilityTraits = active ? [.button, .selected] : .button
        if changed { setNeedsLayout() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setPasteEnabled(_ enabled: Bool) {
        buttons.first { $0.accessibilityIdentifier == "selection-paste" }?.isEnabled = enabled
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap: CGFloat = 4
        let height: CGFloat = 44
        var x = gap
        let y = (bounds.height - height) / 2
        for button in buttons where !button.isHidden {
            let width = button.intrinsicContentSize.width + 16
            button.frame = CGRect(x: x, y: y, width: max(44, width), height: height)
            x += button.frame.width + gap
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let gap: CGFloat = 4
        var width = gap
        for button in buttons where !button.isHidden {
            width += max(44, button.intrinsicContentSize.width + 16) + gap
        }
        return CGSize(width: width, height: 52)
    }

    private func make(_ title: String, _ identifier: String, _ action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(BarChrome.ink, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        button.accessibilityIdentifier = identifier
        button.accessibilityLabel = title
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func copyTapped() { onCopy?() }
    @objc private func cutTapped() { onCut?() }
    @objc private func pasteTapped() { onPaste?() }
    @objc private func duplicateTapped() { onDuplicate?() }
    @objc private func rotateTapped() { onRotate?() }
    @objc private func recolourTapped() { onRecolour?() }
    @objc private func deleteTapped() { onDelete?() }
    @objc private func editPointsTapped() { onEditPoints?() }
}
