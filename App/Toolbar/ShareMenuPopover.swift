import UIKit

/// Actions in the editor's Share menu (`docs/SHARING.md`, section 2).
enum ShareAction: String, CaseIterable {
    case pdf
    case print
    case copy
    case xournal
}

struct ShareMenuItem: Equatable {
    var id: ShareAction
    var label: String
    var hint: String

    static func items(hasPdf: Bool) -> [ShareMenuItem] {
        [
            ShareMenuItem(id: .pdf, label: "Share as PDF", hint: "Your pages with your writing on them"),
            ShareMenuItem(id: .print, label: "Print", hint: "Send your pages to a printer"),
            ShareMenuItem(id: .copy, label: "Save a copy", hint: "A Kallio notebook file you can open on any device"),
            ShareMenuItem(
                id: .xournal,
                label: "Export for Xournal++",
                hint: hasPdf ? "A .zip with the .xopp file and its PDF" : "The .xopp file"
            ),
        ]
    }
}

/// Right-aligned Share menu popover under the toolbar's Share button.
/// Exact labels, order, hints, and primary highlight mirror `xournal-web/src/ui/ShareMenu.tsx`.
final class ShareMenuPopover: UIView {
    var onSelect: ((ShareAction) -> Void)?

    private var rows: [ShareAction: ShareRowButton] = [:]
    private let order: [ShareAction] = [.pdf, .print, .copy, .xournal]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        layer.shadowColor = UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 1).cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        clipsToBounds = false
        isHidden = true
        accessibilityIdentifier = "share-menu"
        accessibilityLabel = "Share options"

        for (index, item) in ShareMenuItem.items(hasPdf: false).enumerated() {
            let row = ShareRowButton(item: item, primary: index == 0)
            row.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside)
            row.tag = index
            rows[item.id] = row
            addSubview(row)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(hasPdf: Bool, busy: Bool) {
        let items = ShareMenuItem.items(hasPdf: hasPdf)
        for item in items {
            guard let row = rows[item.id] else { continue }
            row.apply(item: item, enabled: !busy)
        }
        setNeedsLayout()
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = min(312, max(240, size.width - 16))
        var height: CGFloat = 16
        for action in order {
            guard let row = rows[action] else { continue }
            height += row.fittingHeight(forWidth: width - 16) + 4
        }
        return CGSize(width: width, height: height - 4)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.borderColor = BarChrome.line.cgColor
        let contentWidth = bounds.width - 16
        var y: CGFloat = 8
        for action in order {
            guard let row = rows[action] else { continue }
            let h = row.fittingHeight(forWidth: contentWidth)
            row.frame = CGRect(x: 8, y: y, width: contentWidth, height: h)
            y += h + 4
        }
    }

    @objc private func rowTapped(_ sender: UIControl) {
        guard order.indices.contains(sender.tag) else { return }
        onSelect?(order[sender.tag])
    }
}

private final class ShareRowButton: UIControl {
    private let titleLabel = UILabel()
    private let hintLabel = UILabel()
    private let isPrimary: Bool

    init(item: ShareMenuItem, primary: Bool) {
        self.isPrimary = primary
        super.init(frame: .zero)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (row: ShareRowButton, _: UITraitCollection) in
            row.updateColors()
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "share-action-\(item.id.rawValue)"
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.numberOfLines = 1
        titleLabel.isUserInteractionEnabled = false

        hintLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        hintLabel.numberOfLines = 2
        hintLabel.isUserInteractionEnabled = false

        addSubview(titleLabel)
        addSubview(hintLabel)
        apply(item: item, enabled: true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func apply(item: ShareMenuItem, enabled: Bool) {
        titleLabel.text = item.label
        hintLabel.text = item.hint
        accessibilityLabel = item.label
        accessibilityHint = item.hint
        accessibilityValue = item.hint
        isEnabled = enabled
        if !enabled {
            accessibilityTraits = [.button, .notEnabled]
        } else {
            accessibilityTraits = .button
        }
        alpha = enabled ? 1.0 : 0.45
        updateColors()
    }

    override var isHighlighted: Bool {
        didSet { updateColors() }
    }


    private func updateColors() {
        if isPrimary {
            backgroundColor = isHighlighted
                ? BarChrome.accent.withAlphaComponent(0.22)
                : BarChrome.accent.withAlphaComponent(0.12)
            titleLabel.textColor = BarChrome.accent
            hintLabel.textColor = BarChrome.muted
        } else {
            backgroundColor = isHighlighted ? BarChrome.pressed : .clear
            titleLabel.textColor = BarChrome.ink
            hintLabel.textColor = BarChrome.muted
        }
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        let inner = max(40, width - 24)
        let titleH = ceil(titleLabel.sizeThatFits(CGSize(width: inner, height: 40)).height)
        let hintH = ceil(hintLabel.sizeThatFits(CGSize(width: inner, height: 60)).height)
        return max(52, 10 + titleH + 2 + hintH + 10)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inner = max(40, bounds.width - 24)
        let titleH = ceil(titleLabel.sizeThatFits(CGSize(width: inner, height: 40)).height)
        let hintH = ceil(hintLabel.sizeThatFits(CGSize(width: inner, height: 60)).height)
        titleLabel.frame = CGRect(x: 12, y: 10, width: inner, height: titleH)
        hintLabel.frame = CGRect(x: 12, y: 10 + titleH + 2, width: inner, height: hintH)
    }
}
