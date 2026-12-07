import UIKit

/// The "X.pdf is missing, so these pages are blank." reminder, in its own strip under the
/// toolbar. The canvas is inset by `height` while it shows, so it never covers ink.
/// A `UIControl`, so a touch on the strip counts as chrome and does not start a stroke.
final class MissingPdfStrip: UIControl {
    static let height: CGFloat = 48
    /// Below `narrowBelow` the text gets the full width and the buttons their own row.
    static let narrowHeight: CGFloat = 100
    static let narrowBelow: CGFloat = 560

    static func height(forWidth width: CGFloat) -> CGFloat {
        width < narrowBelow ? narrowHeight : height
    }

    /// The buttons are drawn 32–36 pt tall: the strip above and below them still counts.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        snappingToControl(point, hit: super.hitTest(point, with: event))
    }

    private let tint = UIView()
    private let hairline = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "missing-pdf-bar"
        backgroundColor = .systemBackground
        tint.backgroundColor = UIColor.systemYellow.withAlphaComponent(0.18)
        tint.isUserInteractionEnabled = false
        hairline.backgroundColor = .separator
        hairline.isUserInteractionEnabled = false
        addSubview(tint)
        addSubview(hairline)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        tint.frame = bounds
        let line = 1 / max(traitCollection.displayScale, 1)
        hairline.frame = CGRect(x: 0, y: bounds.height - line, width: bounds.width, height: line)
        sendSubviewToBack(hairline)
        sendSubviewToBack(tint)
    }
}
