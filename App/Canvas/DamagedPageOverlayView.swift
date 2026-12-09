import UIKit
import XoppCore

/// A page whose entry could not be read (spec §8): the paper and its PDF page still show, with a
/// short note over them. The page is never edited; the other pages work normally.
final class DamagedPageOverlayView: UIView {
    static let message = "This page is damaged and can't be shown. The other pages are fine."

    private let label = UILabel()

    init(pageIndex: Int) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        accessibilityIdentifier = "page-damaged-\(pageIndex + 1)"
        accessibilityLabel = Self.message

        label.text = Self.message
        label.font = .systemFont(ofSize: 15)
        label.textColor = BarChrome.muted
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
