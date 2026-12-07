import UIKit
import XoppCore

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

    private static let gap: CGFloat = 4

    /// Frames for the visible buttons in a bar at most `maxWidth` wide, one row if they fit.
    private func rows(maxWidth: CGFloat) -> [(UIButton, CGRect)] {
        let shown = buttons.filter { !$0.isHidden }
        let frames = wrapRows(
            widths: shown.map { max(44, $0.intrinsicContentSize.width + 16) },
            height: 44,
            maxWidth: maxWidth - Self.gap * 2,
            spacing: Self.gap,
            rowSpacing: Self.gap
        )
        return zip(shown, frames).map { ($0, $1.offsetBy(dx: Self.gap, dy: Self.gap)) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (button, frame) in rows(maxWidth: bounds.width) { button.frame = frame }
    }

    /// `size.width` is the room there is; zero means the window the bar is in.
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let room = size.width > 0 ? size.width : (superview.map { $0.bounds.width - 16 } ?? .greatestFiniteMagnitude)
        let box = boundingSize(rows(maxWidth: room).map(\.1))
        return CGSize(width: box.width + Self.gap, height: box.height + Self.gap)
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
