import UIKit
import XoppCore

enum CanvasTool: String {
    case pen
    case highlighter
    case eraser
    case select
    case text
    case shape
}

/// The drawing tools. Each target stays 44 pt. The row does not grow when the tool changes.
final class ToolButtons: UIView {
    var onTool: ((CanvasTool) -> Void)?
    private(set) var tool: CanvasTool = .pen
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
            button.tintColor = BarChrome.ink
            button.accessibilityLabel = label
            button.accessibilityIdentifier = identifier
            button.tag = order.firstIndex { $0.0 == tool } ?? 0
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            button.layer.cornerRadius = 10
            buttons[tool] = button
            addSubview(button)
        }
        reflect(.pen)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 44
        var x: CGFloat = 0
        for item in order {
            buttons[item.0]?.frame = CGRect(x: x, y: 0, width: side, height: bounds.height)
            x += side + 2
        }
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: CGFloat(order.count) * 46 - 2, height: 44)
    }

    func reflect(_ tool: CanvasTool) {
        self.tool = tool
        for (item, button) in buttons {
            let on = item == tool
            button.backgroundColor = on ? BarChrome.pressed : .clear
            button.accessibilityValue = on ? "selected" : nil
        }
    }

    func button(for tool: CanvasTool) -> UIButton? { buttons[tool] }

    @objc private func tapped(_ sender: UIButton) {
        guard order.indices.contains(sender.tag) else { return }
        onTool?(order[sender.tag].0)
    }
}
