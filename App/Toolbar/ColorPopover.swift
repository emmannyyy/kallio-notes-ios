import UIKit
import XoppCore

/// The palette under a colour slot. One tap picks a colour and closes.
final class ColorPopover: UIView {
    var onPick: ((Rgba) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 14
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        for (index, entry) in paletteColors.enumerated() {
            let button = UIButton(type: .custom)
            button.backgroundColor = BarChrome.uiColor(entry.color)
            button.layer.cornerRadius = 14
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor(white: 0, alpha: 0.35).cgColor
            button.accessibilityLabel = entry.name
            button.tag = index
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            addSubview(button)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let buttons = subviews.compactMap { $0 as? UIButton }
        for (index, button) in buttons.enumerated() {
            let column = index % 6
            let row = index / 6
            button.frame = CGRect(x: 8 + CGFloat(column) * 32, y: 8 + CGFloat(row) * 32, width: 28, height: 28)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tapped(_ sender: UIButton) {
        guard paletteColors.indices.contains(sender.tag) else { return }
        onPick?(paletteColors[sender.tag].color)
    }
}
