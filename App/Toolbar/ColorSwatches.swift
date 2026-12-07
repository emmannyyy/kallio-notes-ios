import UIKit
import XoppCore

/// The last custom colours picked, shared by every palette (`xournal-recent-colors`).
enum RecentColors {
    static var all: [Rgba] {
        storedRecentColors(UserDefaults.standard.string(forKey: prefRecentColors) ?? "")
    }

    /// Call for every colour picked. The fixed palette colours are not recorded.
    static func note(_ color: Rgba) {
        let next = addRecentColor(color, to: all)
        UserDefaults.standard.set(recentColorsToPref(next), forKey: prefRecentColors)
    }
}

extension BarChrome {
    /// One round colour swatch.
    static func swatch(_ color: Rgba, diameter: CGFloat) -> UIButton {
        let button = UIButton(type: .custom)
        button.backgroundColor = uiColor(color)
        button.layer.cornerRadius = diameter / 2
        button.layer.borderWidth = 1
        // Mid grey, so very dark and very light colours both stand out in either appearance.
        button.layer.borderColor = UIColor(white: 0.5, alpha: 0.7).cgColor
        return button
    }
}

/// The last entry of every palette: a rainbow ring with a plus, which opens the colour picker.
final class CustomColorSwatch: UIButton {
    private let ring = CAGradientLayer()
    private let hole = CAShapeLayer()
    private let plus = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityLabel = "Custom colour"
        accessibilityIdentifier = "color-custom"
        ring.type = .conic
        ring.startPoint = CGPoint(x: 0.5, y: 0.5)
        ring.endPoint = CGPoint(x: 0.5, y: 0)
        ring.colors = stride(from: 0.0, through: 360, by: 60).map {
            BarChrome.uiColor(hsvToRgb(Hsv(h: $0, s: 1, v: 1))).cgColor
        }
        ring.mask = hole
        hole.fillRule = .evenOdd
        plus.lineWidth = 2
        plus.lineCap = .round
        layer.addSublayer(ring)
        layer.addSublayer(plus)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (swatch: CustomColorSwatch, _: UITraitCollection) in
            swatch.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        let square = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        ring.frame = square
        let outer = CGRect(origin: .zero, size: square.size)
        let path = UIBezierPath(ovalIn: outer)
        path.append(UIBezierPath(ovalIn: outer.insetBy(dx: side * 0.17, dy: side * 0.17)))
        hole.path = path.cgPath
        let arm = side * 0.18
        let cross = UIBezierPath()
        cross.move(to: CGPoint(x: square.midX - arm, y: square.midY))
        cross.addLine(to: CGPoint(x: square.midX + arm, y: square.midY))
        cross.move(to: CGPoint(x: square.midX, y: square.midY - arm))
        cross.addLine(to: CGPoint(x: square.midX, y: square.midY + arm))
        plus.path = cross.cgPath
        plus.strokeColor = BarChrome.ink.resolvedColor(with: traitCollection).cgColor
    }
}
