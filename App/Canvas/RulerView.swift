import KallioEditor
import UIKit
import XoppCore

/// The ruler body, drawn level in its own bounds and placed with `center` and `transform`, so moving
/// and turning it costs no redraw. Its size is fixed on screen; its ticks are page centimetres at
/// `zoom`. Touches only land on the body: the rest of the canvas stays reachable.
final class RulerView: UIView {
    var zoom: CGFloat = 1 {
        didSet { if abs(oldValue - zoom) > 0.0001 { setNeedsDisplay() } }
    }
    /// The angle while turning, or the length while drawing. `s` is screen points from the left end.
    var label: RulerLabel? {
        didSet { if oldValue != label { setNeedsDisplay() } }
    }

    private static let body = UIColor(red: 236 / 255, green: 240 / 255, blue: 248 / 255, alpha: 0.86)
    private static let edge = UIColor(red: 40 / 255, green: 52 / 255, blue: 80 / 255, alpha: 0.6)
    private static let ink = UIColor(red: 30 / 255, green: 36 / 255, blue: 52 / 255, alpha: 0.9)

    private static let knobRadius: CGFloat = 13

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isHidden = true
        isMultipleTouchEnabled = true
        layer.actions = NoAnimation.actions
        layer.allowsEdgeAntialiasing = true
        isAccessibilityElement = true
        accessibilityIdentifier = "ruler-overlay"
        accessibilityLabel = "Ruler"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ ruler: ScreenRuler?) {
        guard let ruler else {
            isHidden = true
            return
        }
        let size = CGSize(width: CGFloat(ruler.length), height: CGFloat(screenRulerThickness))
        if bounds.size != size {
            bounds = CGRect(origin: .zero, size: size)
            setNeedsDisplay()
        }
        center = CGPoint(x: ruler.cx, y: ruler.cy)
        transform = CGAffineTransform(rotationAngle: CGFloat(ruler.angle))
        accessibilityValue = formatDegrees(-ruler.angle)
        isHidden = false
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let width = bounds.width
        let height = bounds.height
        let hair = 1 / max(contentScaleFactor, 1)

        let outline = UIBezierPath(roundedRect: bounds.insetBy(dx: hair / 2, dy: hair / 2), cornerRadius: 4)
        Self.body.setFill()
        outline.fill()
        Self.edge.setStroke()
        outline.lineWidth = hair * 2
        outline.stroke()

        let ticks = rulerTicks(zoom: Double(zoom))
        let step = CGFloat(ticks.pointsPerCm) / CGFloat(ticks.perCm)
        let count = Int((width / step).rounded(.down))
        ctx.setStrokeColor(Self.ink.cgColor)
        ctx.setLineWidth(max(hair, 0.75))
        ctx.beginPath()
        for index in 0...max(0, count) {
            let x = CGFloat(index) * step
            let whole = index % ticks.perCm == 0
            let half = ticks.perCm == 10 && index % 5 == 0
            let length: CGFloat = whole ? 15 : (half ? 10 : 6)
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: length))
            ctx.move(to: CGPoint(x: x, y: height))
            ctx.addLine(to: CGPoint(x: x, y: height - length * 0.6))
        }
        ctx.strokePath()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: Self.ink,
        ]
        var cm = 0
        while CGFloat(Double(cm) * ticks.pointsPerCm) <= width + 0.001 {
            let text = "\(cm)" as NSString
            let size = text.size(withAttributes: attributes)
            let x = CGFloat(Double(cm) * ticks.pointsPerCm)
            // The first and last numbers stay inside the body.
            let left = min(max(x - size.width / 2, 2), width - size.width - 2)
            // A number the turn knob would cover is left out.
            let knobX = width - CGFloat(screenRulerKnobInset)
            if left + size.width < knobX - Self.knobRadius - 2 || left > knobX + Self.knobRadius + 2 {
                text.draw(at: CGPoint(x: left, y: 18), withAttributes: attributes)
            }
            cm += ticks.labelEvery
        }
        ("cm" as NSString).draw(at: CGPoint(x: 6, y: height - 27), withAttributes: attributes)

        drawKnob(ctx)
        if let label { drawLabel(label, ctx) }
    }

    private func drawKnob(_ ctx: CGContext) {
        let centre = CGPoint(x: bounds.width - CGFloat(screenRulerKnobInset), y: bounds.height / 2)
        let radius = Self.knobRadius
        ctx.setFillColor(UIColor(red: 0x3d / 255, green: 0x6d / 255, blue: 0xf2 / 255, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        ctx.setStrokeColor(UIColor.white.cgColor)
        ctx.setLineWidth(1.8)
        ctx.addArc(center: centre, radius: radius * 0.5, startAngle: -.pi * 0.9, endAngle: .pi * 0.55, clockwise: false)
        ctx.strokePath()
    }

    private func drawLabel(_ label: RulerLabel, _ ctx: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: UIColor.white,
        ]
        let text = label.text as NSString
        let size = text.size(withAttributes: attributes)
        let width = size.width + 16
        let height: CGFloat = 24
        let x = min(max(CGFloat(label.s) - width / 2, 0), bounds.width - width)
        let box = CGRect(x: x, y: bounds.midY - height / 2 + 6, width: width, height: height)
        UIColor(red: 31 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.9).setFill()
        UIBezierPath(roundedRect: box, cornerRadius: 6).fill()
        text.draw(at: CGPoint(x: box.minX + 8, y: box.midY - size.height / 2), withAttributes: attributes)
    }
}
