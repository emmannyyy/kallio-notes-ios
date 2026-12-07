import UIKit
import XoppCore

/// The palette under a colour slot: the fixed colours, "Custom colour", then the recent custom ones.
/// One tap picks a colour and closes.
final class ColorPopover: UIView {
    var onPick: ((Rgba) -> Void)?
    var onCustom: (() -> Void)?

    private static let columns = 6
    private static let step: CGFloat = 32
    private static let side: CGFloat = 28

    private var fixed: [UIButton] = []
    private var recent: [UIButton] = []
    private var recentColors: [Rgba] = []
    private let custom = CustomColorSwatch()
    private let divider = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 14
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        // It lies over the Pen options, which have the same background.
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 6)
        for (index, entry) in paletteColors.enumerated() {
            let button = BarChrome.swatch(entry.color, diameter: Self.side)
            button.accessibilityLabel = entry.name
            button.tag = index
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            fixed.append(button)
            addSubview(button)
        }
        custom.addTarget(self, action: #selector(customTapped), for: .touchUpInside)
        addSubview(custom)
        divider.backgroundColor = BarChrome.line
        addSubview(divider)
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The swatches are 28 pt: the gaps around them still count.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        snappingToControl(point, hit: super.hitTest(point, with: event))
    }

    /// Reads the recent colours again. Call before showing the palette.
    func reload() {
        let next = RecentColors.all
        guard next != recentColors || recent.count != next.count else {
            divider.isHidden = next.isEmpty
            return
        }
        recentColors = next
        recent.forEach { $0.removeFromSuperview() }
        recent = next.enumerated().map { index, color in
            let button = BarChrome.swatch(color, diameter: Self.side)
            button.accessibilityLabel = "Recent colour \(colorToHex(color))"
            button.accessibilityIdentifier = "color-recent-\(index)"
            button.tag = index
            button.addTarget(self, action: #selector(recentTapped(_:)), for: .touchUpInside)
            addSubview(button)
            return button
        }
        divider.isHidden = next.isEmpty
        setNeedsLayout()
    }

    private static func rows(_ count: Int) -> Int { (count + columns - 1) / columns }

    var preferredSize: CGSize {
        var height = 16 + CGFloat(Self.rows(fixed.count + 1)) * Self.step - (Self.step - Self.side)
        if !recent.isEmpty {
            height += 9 + CGFloat(Self.rows(recent.count)) * Self.step
        }
        return CGSize(width: 16 + CGFloat(Self.columns) * Self.step - (Self.step - Self.side), height: height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        func place(_ views: [UIView], top: CGFloat) {
            for (index, view) in views.enumerated() {
                view.frame = CGRect(
                    x: 8 + CGFloat(index % Self.columns) * Self.step,
                    y: top + CGFloat(index / Self.columns) * Self.step,
                    width: Self.side,
                    height: Self.side
                )
            }
        }
        place(fixed + [custom], top: 8)
        let below = 8 + CGFloat(Self.rows(fixed.count + 1)) * Self.step
        divider.frame = CGRect(x: 10, y: below, width: bounds.width - 20, height: 1)
        place(recent, top: below + 7)
    }

    @objc private func tapped(_ sender: UIButton) {
        guard paletteColors.indices.contains(sender.tag) else { return }
        onPick?(paletteColors[sender.tag].color)
    }

    @objc private func recentTapped(_ sender: UIButton) {
        guard recentColors.indices.contains(sender.tag) else { return }
        onPick?(recentColors[sender.tag])
    }

    @objc private func customTapped() { onCustom?() }
}
