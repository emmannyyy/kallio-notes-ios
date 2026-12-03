import UIKit
import XoppCore

enum CanvasTool: String {
    case pen
    case highlighter
    case eraser
    case select
    case text
    case shape
    case latex
    case laser
    /// PDF-11: pan, follow PDF links, select and copy PDF text; nothing draws.
    case read
    /// TLS-02: Study Tape.
    case tape
}

/// The drawing tools. Each target is 44 pt (36–40 pt on iPad mini portrait or in Split View,
/// see `EditorToolbar.compactSlots`; below that they fold into More tools). The row does not grow when the tool changes.
final class ToolButtons: UIView {
    var onTool: ((CanvasTool) -> Void)?
    /// Button side. The toolbar narrows it on a small iPad in portrait or in Split View.
    var slotSize: CGFloat = 44 {
        didSet {
            guard abs(oldValue - slotSize) > 0.1 else { return }
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }
    private(set) var tool: CanvasTool = .pen
    /// #82: tools folded into More tools on a narrow window. They keep their order there.
    var folded: Set<CanvasTool> = [] {
        didSet {
            guard folded != oldValue else { return }
            for (item, button) in buttons {
                button.isHidden = folded.contains(item)
            }
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }
    private var buttons: [CanvasTool: UIButton] = [:]

    private let order: [(CanvasTool, String, String, UIImage?)] = [
        (.pen, "Pen", "tool-pen", ToolbarIcon.pen),
        (.highlighter, "Highlighter", "tool-highlighter", ToolbarIcon.highlighter),
        (.eraser, "Eraser", "tool-eraser", ToolbarIcon.eraser),
        (.shape, "Shapes", "tool-shapes", ToolbarIcon.shapes),
        (.text, "Text", "tool-text", ToolbarIcon.text),
        (.select, "Select", "tool-select", ToolbarIcon.select),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (tool, label, identifier, icon) in order {
            let button = UIButton(type: .system)
            button.setImage(icon, for: .normal)
            button.accessibilityLabel = label
            button.accessibilityIdentifier = identifier
            button.tag = order.firstIndex { $0.0 == tool } ?? 0
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            BarChrome.chip(button, on: false)
            buttons[tool] = button
            addSubview(button)
        }
        reflect(.pen)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = slotSize
        var x: CGFloat = 0
        for item in order where !folded.contains(item.0) {
            buttons[item.0]?.frame = CGRect(x: x, y: 0, width: side, height: bounds.height)
            x += side + 2
        }
    }

    var toolCount: Int { order.count }
    var visibleCount: Int { order.count - folded.count }

    override var intrinsicContentSize: CGSize {
        CGSize(width: max(0, CGFloat(visibleCount) * (slotSize + 2) - 2), height: 44)
    }

    func reflect(_ tool: CanvasTool) {
        self.tool = tool
        for (item, button) in buttons {
            let on = item == tool
            BarChrome.chip(button, on: on)
            button.accessibilityValue = on ? "selected" : nil
        }
    }

    /// The visible button of `tool`; nil when it is folded into More tools.
    func button(for tool: CanvasTool) -> UIButton? {
        folded.contains(tool) ? nil : buttons[tool]
    }

    @objc private func tapped(_ sender: UIButton) {
        guard order.indices.contains(sender.tag) else { return }
        onTool?(order[sender.tag].0)
    }
}
