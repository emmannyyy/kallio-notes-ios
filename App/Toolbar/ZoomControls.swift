import UIKit

/// One percentage button. Minus, plus, and Fit width open under it and do not resize the bar.
final class ZoomControls: UIView {
    var onZoomOut: (() -> Void)?
    var onZoomIn: (() -> Void)?
    var onFit: (() -> Void)?

    private let button = UIButton(type: .system)
    private let pop = UIView()
    private var fitButton: UIButton!
    private var open = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        button.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        button.setTitleColor(BarChrome.muted, for: .normal)
        button.accessibilityIdentifier = "zoom"
        button.addTarget(self, action: #selector(toggle), for: .touchUpInside)
        pop.backgroundColor = BarChrome.pop
        pop.layer.cornerRadius = 14
        pop.isHidden = true
        let out = item("−", "Zoom out", #selector(zoomOut))
        let inn = item("+", "Zoom in", #selector(zoomIn))
        let fit = item("Fit", "Fit width", #selector(fit))
        fitButton = fit
        out.frame = CGRect(x: 8, y: 8, width: 44, height: 36)
        inn.frame = CGRect(x: 56, y: 8, width: 44, height: 36)
        fit.frame = CGRect(x: 104, y: 8, width: 88, height: 36)
        pop.addSubview(out)
        pop.addSubview(inn)
        pop.addSubview(fit)
        addSubview(button)
        addSubview(pop)
        setLabel("100%")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setLabel(_ text: String) {
        button.setTitle(text, for: .normal)
        button.accessibilityLabel = "Zoom \(text)"
    }

    func setWhiteboard(_ on: Bool) {
        fitButton.setTitle(on ? "Fit all" : "Fit", for: .normal)
        fitButton.accessibilityLabel = on ? "Fit to content" : "Fit width"
    }

    var isOpen: Bool { open }

    func close() {
        guard open else { return }
        open = false
        pop.isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        pop.frame = CGRect(x: bounds.width - 200, y: bounds.height + 6, width: 200, height: 52)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) { return true }
        return open && pop.frame.contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if open {
            let local = pop.convert(point, from: self)
            if let hit = pop.snappingToControl(local, hit: pop.hitTest(local, with: event)) { return hit }
        }
        return super.hitTest(point, with: event)
    }

    private func item(_ title: String, _ label: String, _ action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(BarChrome.ink, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: title == "Fit" ? 15 : 20, weight: .semibold)
        button.accessibilityLabel = label
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func toggle() {
        open.toggle()
        pop.isHidden = !open
    }

    @objc private func zoomOut() { onZoomOut?() }
    @objc private func zoomIn() { onZoomIn?() }
    @objc private func fit() {
        open = false
        pop.isHidden = true
        onFit?()
    }
}
