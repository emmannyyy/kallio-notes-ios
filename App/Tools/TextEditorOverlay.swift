import UIKit
import XoppRender

/// A `UITextView` on the page, scaled with the zoom, using the same face and line metrics as `TextPainter`.
/// Built on TextKit 1 (`NSLayoutManager`): TextKit 2 ignores a fixed line height.
/// The keyboard does not inset this view. The page scrolls only when the field would sit under it.
final class TextEditorOverlay: UITextView, UITextViewDelegate {
    var onChange: ((String) -> Void)?

    private var fontSpec = "Sans"
    private var pageSize = 12.0
    /// TXT-05: the width in points the box wraps at while typing; `nil` keeps each line as typed.
    private(set) var wrap: Double?
    private var metrics = textEditorMetrics(font: "Sans", size: 12, text: " ")
    /// The box's width and height in points as it will render (at least 4 × size wide).
    var boxWidth: Double { metrics.width }
    var boxHeight: Double { metrics.height }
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
        if LaunchArgs.current.contains("-xwUITest") {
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

    func present(text: String, font: String, size: Double, color: UIColor, zoom: CGFloat, at origin: CGPoint, wrap: Double? = nil) {
        fontSpec = font
        pageSize = size
        self.wrap = wrap
        applyWrapMode()
        metrics = textEditorMetrics(font: font, size: size, text: text, wrap: wrap)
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

    /// TXT-05: wrap at `width` points from now on (live, while the handle is dragged).
    func setWrap(_ width: Double?) {
        wrap = width
        applyWrapMode()
        metrics = textEditorMetrics(font: fontSpec, size: pageSize, text: text ?? "", wrap: width)
        let paint = textColor ?? .black
        let range = selectedRange
        applying = true
        textStorage.setAttributes(attributes(paint), range: NSRange(location: 0, length: textStorage.length))
        typingAttributes = attributes(paint)
        selectedRange = range
        applying = false
    }

    /// The container as UIKit sized it before the first wrap, put back when a box has no wrap.
    private var unwrappedContainer: CGSize?

    private func applyWrapMode() {
        if let wrap {
            if unwrappedContainer == nil { unwrappedContainer = textContainer.size }
            textContainer.lineBreakMode = .byWordWrapping
            // A hair of slack so a line the renderer fits exactly is not pushed down by rounding.
            textContainer.size = CGSize(width: wrap + 0.5, height: .greatestFiniteMagnitude)
        } else if let unwrapped = unwrappedContainer {
            unwrappedContainer = nil
            textContainer.lineBreakMode = .byClipping
            textContainer.size = unwrapped
        }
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
        metrics = textEditorMetrics(font: fontSpec, size: pageSize, text: raw, wrap: wrap)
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
        paragraph.lineBreakMode = wrap != nil ? .byWordWrapping : .byClipping
        return [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
    }
}

/// TXT-05: the handle on the open text box's right edge. Dragging it sets the width the text wraps at.
/// 28 pt wide so a finger or the Pencil can hit it; a `UIControl`, so the canvas treats it as chrome
/// and the text tool's tap does not commit the box. Adjustable for VoiceOver (±10 pt).
final class TextWrapHandle: UIControl {
    static let hitWidth: CGFloat = 28
    var onAdjust: ((Double) -> Void)?
    private let grip = UIView()
    private var width = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        backgroundColor = .clear
        grip.isUserInteractionEnabled = false
        grip.backgroundColor = BarChrome.accent
        grip.layer.cornerRadius = 3
        grip.layer.borderWidth = 1.5
        grip.layer.borderColor = UIColor.white.cgColor
        addSubview(grip)
        isAccessibilityElement = true
        accessibilityIdentifier = "text-wrap-handle"
        accessibilityLabel = "Text box width"
        accessibilityHint = "Drag to set the width the text wraps at"
        accessibilityTraits = .adjustable
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(width: Double) {
        self.width = width
        accessibilityValue = "\(Int(width.rounded()))"
        isHidden = false
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gripHeight = min(bounds.height - 8, 30)
        grip.frame = CGRect(x: bounds.midX - 3, y: bounds.midY - gripHeight / 2, width: 6, height: max(14, gripHeight))
    }

    override func accessibilityIncrement() { onAdjust?(width + 10) }
    override func accessibilityDecrement() { onAdjust?(width - 10) }
}
