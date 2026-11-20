import UIKit
import XoppCore

/// Floats under the bar. The bar itself does not change size when this opens.
final class OptionsPill: UIView {
    var onEraserMode: ((EraserMode) -> Void)?
    var onSelectMode: ((Bool) -> Void)?
    let whole = UIButton(type: .system)
    let split = UIButton(type: .system)
    let rect = UIButton(type: .system)
    let lasso = UIButton(type: .system)
    let note = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 16
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        style(whole, title: "Whole", identifier: "eraser-stroke")
        style(split, title: "Split", identifier: "eraser-standard")
        whole.addTarget(self, action: #selector(pickWhole), for: .touchUpInside)
        split.addTarget(self, action: #selector(pickSplit), for: .touchUpInside)
        style(rect, title: "Rectangle", identifier: "select-rect")
        style(lasso, title: "Lasso", identifier: "select-lasso")
        rect.addTarget(self, action: #selector(pickRect), for: .touchUpInside)
        lasso.addTarget(self, action: #selector(pickLasso), for: .touchUpInside)
        note.font = .systemFont(ofSize: 15)
        note.textColor = BarChrome.ink
        note.numberOfLines = 2
        addSubview(whole)
        addSubview(split)
        addSubview(rect)
        addSubview(lasso)
        addSubview(note)
        rect.isHidden = true
        lasso.isHidden = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func showEraser(mode: EraserMode) {
        isHidden = false
        whole.isHidden = false
        split.isHidden = false
        note.isHidden = true
        rect.isHidden = true
        lasso.isHidden = true
        mark(whole, on: mode == .stroke)
        mark(split, on: mode == .standard)
        accessibilityLabel = "Eraser options"
    }

    func showSelect(lasso on: Bool) {
        isHidden = false
        whole.isHidden = true
        split.isHidden = true
        note.isHidden = true
        rect.isHidden = false
        lasso.isHidden = false
        mark(rect, on: !on)
        mark(lasso, on: on)
        accessibilityLabel = "Select options"
    }

    func showNote(_ text: String) {
        isHidden = false
        whole.isHidden = true
        split.isHidden = true
        rect.isHidden = true
        lasso.isHidden = true
        note.isHidden = false
        note.text = text
        accessibilityLabel = "Tool options"
    }

    func hide() {
        isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        whole.frame = CGRect(x: 8, y: 8, width: 84, height: 36)
        split.frame = CGRect(x: 98, y: 8, width: 84, height: 36)
        rect.frame = CGRect(x: 8, y: 8, width: 110, height: 36)
        lasso.frame = CGRect(x: 126, y: 8, width: 90, height: 36)
        note.frame = bounds.insetBy(dx: 12, dy: 8)
    }

    private func style(_ button: UIButton, title: String, identifier: String) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(BarChrome.ink, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        button.accessibilityIdentifier = identifier
        button.layer.cornerRadius = 10
    }

    private func mark(_ button: UIButton, on: Bool) {
        button.backgroundColor = on ? BarChrome.accent : BarChrome.pressed
        button.setTitleColor(on ? .white : BarChrome.ink, for: .normal)
    }

    @objc private func pickWhole() { onEraserMode?(.stroke) }
    @objc private func pickSplit() { onEraserMode?(.standard) }
    @objc private func pickRect() { onSelectMode?(false) }
    @objc private func pickLasso() { onSelectMode?(true) }
}
