import AppKit

/// The window's content: the 44 pt bar slot on top (card 005 fills it) and the canvas
/// slot below (card 003 fills it). Until then the canvas slot shows the page count.
final class EditorViewController: NSViewController {
    static let barHeight: CGFloat = 44

    let barContainer = ColorFillView(fillColor: Palette.bar)
    let canvasContainer = ColorFillView(fillColor: Palette.canvasDesk)
    /// Set by the window controller; the view may load before the document is attached.
    var notebook: NotebookDocument? {
        didSet {
            if isViewLoaded { updatePageLabel() }
        }
    }

    private let hairline = ColorFillView(fillColor: Palette.line)
    private let pageLabel = NSTextField(labelWithString: "")

    override func loadView() {
        let root = DropView()
        root.onDragIn = { [weak self] info in
            self?.dropOperation(for: info) ?? []
        }
        root.onDrop = { [weak self] info in
            self?.performDrop(info) ?? false
        }
        view = root

        hairline.translatesAutoresizingMaskIntoConstraints = false
        barContainer.translatesAutoresizingMaskIntoConstraints = false
        canvasContainer.translatesAutoresizingMaskIntoConstraints = false

        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        pageLabel.alignment = .center
        pageLabel.font = .systemFont(ofSize: 15)
        pageLabel.textColor = Palette.muted
        pageLabel.lineBreakMode = .byTruncatingTail
        canvasContainer.addSubview(pageLabel)

        root.addSubview(barContainer)
        root.addSubview(hairline)
        root.addSubview(canvasContainer)

        NSLayoutConstraint.activate([
            barContainer.topAnchor.constraint(equalTo: root.topAnchor),
            barContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            barContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            barContainer.heightAnchor.constraint(equalToConstant: Self.barHeight),

            hairline.topAnchor.constraint(equalTo: barContainer.bottomAnchor),
            hairline.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 1),

            canvasContainer.topAnchor.constraint(equalTo: hairline.bottomAnchor),
            canvasContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            canvasContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvasContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            pageLabel.centerXAnchor.constraint(equalTo: canvasContainer.centerXAnchor),
            pageLabel.centerYAnchor.constraint(equalTo: canvasContainer.centerYAnchor),
            pageLabel.widthAnchor.constraint(lessThanOrEqualTo: canvasContainer.widthAnchor, constant: -32),
        ])

        updatePageLabel()
    }

    private func updatePageLabel() {
        let count = notebook?.model.pages.count ?? 0
        pageLabel.stringValue = count == 1 ? "1 page" : "\(count) pages"
    }

    // MARK: - Drag and drop

    /// Only a notebook or a PDF is accepted; anything else refuses the drop.
    private func dropOperation(for info: NSDraggingInfo) -> NSDragOperation {
        let urls = Self.fileURLs(from: info)
        guard !urls.isEmpty, urls.allSatisfy(Self.isNotebookOrPDF) else { return [] }
        return .copy
    }

    private func performDrop(_ info: NSDraggingInfo) -> Bool {
        guard dropOperation(for: info) != [] else { return false }
        for url in Self.fileURLs(from: info) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        }
        return true
    }

    private static func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objects = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)
        return objects as? [URL] ?? []
    }

    private static func isNotebookOrPDF(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "xopp" || ext == "pdf"
    }
}

/// The editor's root view: it accepts file drops and forwards them to the controller.
private final class DropView: NSView {
    var onDragIn: ((NSDraggingInfo) -> NSDragOperation)?
    var onDrop: ((NSDraggingInfo) -> Bool)?

    init() {
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragIn?(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragIn?(sender) ?? []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender) ?? false
    }
}

/// A view that paints itself with a dynamic colour, so it follows light and dark.
class ColorFillView: NSView {
    var fillColor: NSColor {
        didSet { needsDisplay = true }
    }

    init(fillColor: NSColor) {
        self.fillColor = fillColor
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // A dynamic colour only resolves against the appearance that is current while
        // drawing, so the layer gets the light or dark value, not the launch-time one.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fillColor.cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// UI_SPEC colours. Light value first, dark value second.
enum Palette {
    static let bar = color(light: 0xF7F8FA, dark: 0x1F2430)
    static let line = color(light: 0xDFE3EA, dark: 0x343B4C)
    static let canvasDesk = color(light: 0xD5D8E0, dark: 0x141821)
    static let ink = color(light: 0x1B1F2A, dark: 0xF4F6FB)
    static let muted = color(light: 0x4F566A, dark: 0xC5CADA)

    static func color(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return srgb(isDark ? dark : light)
        }
    }

    private static func srgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
