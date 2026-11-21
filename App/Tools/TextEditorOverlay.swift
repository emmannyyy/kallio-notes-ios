import UIKit
import XoppRender

/// A `UITextView` on the page, scaled with the zoom, using the same face and line metrics as `TextPainter`.
/// Built on TextKit 1 (`NSLayoutManager`): TextKit 2 ignores a fixed line height.
/// The keyboard does not inset this view. The page scrolls only when the field would sit under it.
final class TextEditorOverlay: UITextView, UITextViewDelegate {
    var onChange: ((String) -> Void)?

    private var fontSpec = "Sans"
    private var pageSize = 12.0
    private var metrics = textEditorMetrics(font: "Sans", size: 12, text: " ")
    private var applying = false

    init() {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 48, height: 24))
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        super.init(frame: .zero, textContainer: container)
        isHidden = true
        accessibilityIdentifier = "text-editor"
        backgroundColor = UIColor.white.withAlphaComponent(0.92)
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        textContainer.lineBreakMode = .byClipping
        textContainer.widthTracksTextView = false
        isScrollEnabled = false
        autocapitalizationType = .sentences
        autocorrectionType = .default
        spellCheckingType = .yes
        smartQuotesType = .no
        smartDashesType = .no
        if ProcessInfo.processInfo.arguments.contains("-xwUITest") {
            // Autocorrect and inline prediction depend on what the simulator keyboard has
            // learned; a pending suggestion swallows the next tap and appends a space.
            autocorrectionType = .no
            spellCheckingType = .no
            inlinePredictionType = .no
        }
        contentInsetAdjustmentBehavior = .never
        automaticallyAdjustsScrollIndicatorInsets = false
        layer.anchorPoint = .zero
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func present(text: String, font: String, size: Double, color: UIColor, zoom: CGFloat, at origin: CGPoint) {
        fontSpec = font
        pageSize = size
        metrics = textEditorMetrics(font: font, size: size, text: text)
        let paint = color
        applying = true
        attributedText = NSAttributedString(string: text, attributes: attributes(paint))
        typingAttributes = attributes(paint)
        applying = false
        textColor = paint
        tintColor = paint
        isHidden = false
        place(zoom: zoom, at: origin)
        becomeFirstResponder()
    }

    func place(zoom: CGFloat, at origin: CGPoint) {
        let width = metrics.width + 8
        let height = metrics.height + textContainerInset.top + 4
        bounds = CGRect(x: 0, y: 0, width: width, height: height)
        layer.position = origin
        transform = CGAffineTransform(scaleX: max(zoom, 0.01), y: max(zoom, 0.01))
    }

    func close() {
        resignFirstResponder()
        isHidden = true
        applying = true
        text = ""
        applying = false
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !applying else { return }
        let raw = textView.text ?? ""
        metrics = textEditorMetrics(font: fontSpec, size: pageSize, text: raw)
        let paint = textColor ?? .black
        let range = selectedRange
        applying = true
        textStorage.setAttributes(attributes(paint), range: NSRange(location: 0, length: textStorage.length))
        typingAttributes = attributes(paint)
        selectedRange = range
        applying = false
        onChange?(raw)
    }

    /// First baseline at `ceil(ascender)`, later lines `lineHeight` apart, matching `TextPainter`.
    /// The top inset is the sub-point gap between the font's ascender and that ceiling.
    /// `lineSpacing` makes up any difference between the font's own line height and the Pango table.
    private func attributes(_ color: UIColor) -> [NSAttributedString.Key: Any] {
        let font = UIFont(name: metrics.postScriptName, size: pageSize) ?? .systemFont(ofSize: pageSize)
        let gap = max(0, metrics.ascent - Double(font.ascender))
        textContainerInset = UIEdgeInsets(top: gap, left: 0, bottom: 0, right: 0)
        let paragraph = NSMutableParagraphStyle()
        let extra = metrics.lineHeight - Double(font.lineHeight)
        paragraph.lineSpacing = extra > 0.05 ? extra : 0
        paragraph.paragraphSpacing = 0
        paragraph.lineBreakMode = .byClipping
        return [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
    }
}
