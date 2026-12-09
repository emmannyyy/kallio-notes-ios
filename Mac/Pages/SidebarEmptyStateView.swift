import AppKit
import KallioEditor

/// Icon, title, a plain explanation and an optional button: an empty sidebar tab that says what
/// it is for, and where to go instead (PDF-09 / PDF-10 empty states).
final class SidebarEmptyStateView: NSView {
    var onAction: (() -> Void)?

    private let iconView = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let text = NSTextField(labelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.contentTintColor = Palette.muted
        iconView.imageScaling = .scaleProportionallyDown
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = Palette.ink
        title.alignment = .center
        title.lineBreakMode = .byWordWrapping
        title.maximumNumberOfLines = 0
        text.font = .systemFont(ofSize: 11)
        text.textColor = Palette.muted
        text.alignment = .center
        text.lineBreakMode = .byWordWrapping
        text.maximumNumberOfLines = 0
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 11, weight: .semibold)
        button.target = self
        button.action = #selector(tapped)
        for child in [iconView, title, text, button] as [NSView] { addSubview(child) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    func show(icon: KallioIcon, title heading: String, text body: String, button label: String? = nil) {
        iconView.image = KallioIconImage.image(icon, side: 22)
        title.stringValue = heading
        text.stringValue = body
        button.title = label ?? ""
        button.isHidden = label == nil
        needsLayout = true
    }

    @objc private func tapped() {
        onAction?()
    }

    override func layout() {
        super.layout()
        let width = max(0, bounds.width - 28)
        let iconHeight: CGFloat = 26
        iconView.frame = NSRect(x: 14, y: 18, width: width, height: iconHeight)
        let titleHeight = Self.height(of: title, width: width)
        title.frame = NSRect(x: 14, y: iconView.frame.maxY + 8, width: width, height: titleHeight)
        let textHeight = Self.height(of: text, width: width)
        text.frame = NSRect(x: 14, y: title.frame.maxY + 6, width: width, height: textHeight)
        if !button.isHidden {
            let size = button.intrinsicContentSize
            button.frame = NSRect(
                x: ((bounds.width - size.width - 12) / 2).rounded(),
                y: text.frame.maxY + 12,
                width: size.width + 12,
                height: max(22, size.height)
            )
        }
    }

    private static func height(of field: NSTextField, width: CGFloat) -> CGFloat {
        guard !field.stringValue.isEmpty else { return 0 }
        let rect = (field.stringValue as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: field.font ?? NSFont.systemFont(ofSize: 11)]
        )
        return ceil(rect.height) + 2
    }
}
