import AppKit
import KallioEditor
import QuartzCore
import XoppCore

/// A page whose entry could not be read (spec §8): the paper and its PDF page still show, with a
/// short note over them. The page is never edited; the other pages work normally.
final class MacDamagedPageOverlayView: NSView {
    static let message = "This page is damaged and can't be shown. The other pages are fine."

    private let label = NSTextField(wrappingLabelWithString: message)

    init(pageIndex: Int) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.zPosition = 60
        // `reloadLayout()` moves the overlay with its page: that must not animate.
        layer?.actions = NoAnimation.actions
        layer?.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0)
        setAccessibilityIdentifier("page-damaged-\(pageIndex + 1)")
        setAccessibilityLabel(Self.message)

        label.font = .systemFont(ofSize: 15)
        // Paper stays white in dark mode, so keep the light-mode muted colour for legibility.
        let muted = KallioPalette.muted.light
        label.textColor = NSColor(
            srgbRed: CGFloat(muted.r) / 255,
            green: CGFloat(muted.g) / 255,
            blue: CGFloat(muted.b) / 255,
            alpha: 1
        )
        label.alignment = .center
        label.maximumNumberOfLines = 0
        label.isEditable = false
        label.isSelectable = false
        label.drawsBackground = false
        label.isBordered = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    /// The note is a picture over the page: the pointer still reaches the canvas under it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
