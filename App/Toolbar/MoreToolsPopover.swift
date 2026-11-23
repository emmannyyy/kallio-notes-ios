import UIKit

/// Popover behind the toolbar's More tools button (matches `MoreTools` in `xournal-web/src/ui/Toolbar.tsx`).
final class MoreToolsPopover: UIView {
    var onTool: ((CanvasTool) -> Void)?

    private let laserButton = UIButton(type: .system)
    private var activeTool: CanvasTool = .pen

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 1).cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        isHidden = true
        accessibilityLabel = "More tools menu"

        var config = UIButton.Configuration.plain()
        config.image = ToolbarIcon.laser
        config.title = "Laser pointer"
        config.imagePadding = 10
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 15, weight: .semibold)
            return out
        }
        laserButton.configuration = config
        laserButton.contentHorizontalAlignment = .leading
        laserButton.accessibilityLabel = "Laser pointer"
        laserButton.accessibilityIdentifier = "tool-laser"
        laserButton.addTarget(self, action: #selector(laserTapped), for: .touchUpInside)
        addSubview(laserButton)
        reflect(tool: .pen)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reflect(tool: CanvasTool) {
        activeTool = tool
        let on = tool == .laser
        BarChrome.chip(laserButton, on: on)
        laserButton.configuration?.baseForegroundColor = on ? BarChrome.onAccent : BarChrome.ink
        laserButton.accessibilityValue = on ? "selected" : nil
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: 196, height: 60)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        laserButton.frame = bounds.insetBy(dx: 8, dy: 8)
    }

    @objc private func laserTapped() {
        onTool?(.laser)
    }
}
