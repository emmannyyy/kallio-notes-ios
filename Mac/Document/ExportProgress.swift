import AppKit

/// The small sheet an export shows while it runs: one line of text and a progress bar.
/// A PDF export counts pages; Export for Xournal++ does not know how long it will take,
/// so the bar spins. There is no Cancel button: the work is a few seconds at most.
final class ExportProgress: NSViewController {
    private static let width: CGFloat = 320
    private static let margin: CGFloat = 20

    private let text: NSTextField
    private let bar = NSProgressIndicator()
    private let indeterminate: Bool

    init(title: String, indeterminate: Bool) {
        text = NSTextField(labelWithString: title)
        self.indeterminate = indeterminate
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 74))

        text.font = .systemFont(ofSize: 13)
        text.alignment = .center
        text.lineBreakMode = .byTruncatingMiddle
        text.translatesAutoresizingMaskIntoConstraints = false

        bar.style = .bar
        bar.controlSize = .small
        bar.isIndeterminate = indeterminate
        bar.minValue = 0
        bar.maxValue = 1
        bar.doubleValue = 0
        bar.translatesAutoresizingMaskIntoConstraints = false
        if indeterminate { bar.startAnimation(nil) }

        container.addSubview(text)
        container.addSubview(bar)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: Self.width),
            text.topAnchor.constraint(equalTo: container.topAnchor, constant: Self.margin),
            text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Self.margin),
            text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Self.margin),
            bar.topAnchor.constraint(equalTo: text.bottomAnchor, constant: 12),
            bar.leadingAnchor.constraint(equalTo: text.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: text.trailingAnchor),
        ])
        view = container
        preferredContentSize = container.frame.size
    }

    /// `page` is 1-based. A determinate sheet also says which page it is on.
    func showPage(_ page: Int, of total: Int) {
        guard !indeterminate else { return }
        bar.maxValue = Double(max(total, 1))
        bar.doubleValue = Double(page)
        text.stringValue = "Making your PDF… page \(page) of \(total)"
    }
}
