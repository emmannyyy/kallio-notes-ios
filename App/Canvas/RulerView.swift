import UIKit
import XoppCore

/// The ruler body in page points, so a centimetre tick stays a centimetre when the page zooms.
final class RulerView: UIView {
    var ruler: Ruler?
    var zoom: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ruler, let ctx = UIGraphicsGetCurrentContext() else { return }
        let scale = max(self.zoom, CGFloat(0.15))
        let hair = 1 / scale
        ctx.saveGState()
        let c = CGFloat(cos(ruler.angle))
        let s = CGFloat(sin(ruler.angle))
        ctx.concatenate(CGAffineTransform(a: c, b: s, c: -s, d: c, tx: CGFloat(ruler.x), ty: CGFloat(ruler.y)))
        let body = CGRect(x: 0, y: 0, width: CGFloat(ruler.length), height: CGFloat(rulerThickness))
        ctx.setFillColor(UIColor(red: 236 / 255, green: 240 / 255, blue: 248 / 255, alpha: 0.82).cgColor)
        ctx.fill(body)
        ctx.setStrokeColor(UIColor(red: 40 / 255, green: 52 / 255, blue: 80 / 255, alpha: 0.55).cgColor)
        ctx.setLineWidth(hair)
        ctx.stroke(body)

        let mm = ptPerCm / 10
        let count = Int((ruler.length / mm).rounded(.down))
        ctx.setStrokeColor(UIColor(red: 30 / 255, green: 36 / 255, blue: 52 / 255, alpha: 0.85).cgColor)
        ctx.setLineWidth(hair)
        ctx.beginPath()
        for i in 0...count {
            let x = CGFloat(Double(i) * mm)
            let len = CGFloat(i % 10 == 0 ? rulerThickness * 0.28 : i % 5 == 0 ? rulerThickness * 0.19 : rulerThickness * 0.11)
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: len))
            ctx.move(to: CGPoint(x: x, y: CGFloat(rulerThickness)))
            ctx.addLine(to: CGPoint(x: x, y: CGFloat(rulerThickness) - len * 0.6))
        }
        ctx.strokePath()

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let cmAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 9),
            .foregroundColor: UIColor(red: 30 / 255, green: 36 / 255, blue: 52 / 255, alpha: 0.9),
            .paragraphStyle: paragraph,
        ]
        var cm = 0
        while Double(cm) * ptPerCm <= ruler.length + 1e-6 {
            let label = "\(cm)" as NSString
            let size = label.size(withAttributes: cmAttrs)
            let x = CGFloat(Double(cm) * ptPerCm)
            label.draw(in: CGRect(x: x - size.width / 2, y: CGFloat(rulerThickness) * 0.31, width: size.width, height: size.height), withAttributes: cmAttrs)
            cm += 1
        }
        ("cm" as NSString).draw(at: CGPoint(x: 4, y: CGFloat(rulerThickness) * 0.62), withAttributes: cmAttrs)

        if let label = ruler.label {
            let font = UIFont.systemFont(ofSize: max(8, 12 / scale), weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
            let text = label.text as NSString
            let size = text.size(withAttributes: attrs)
            let w = size.width + 10 / scale
            let h = 18 / scale
            let x = min(max(CGFloat(label.s) - w / 2, 0), CGFloat(ruler.length) - w)
            let box = CGRect(x: x, y: CGFloat(rulerThickness) / 2 - h / 2 + 4, width: w, height: h)
            ctx.setFillColor(UIColor(red: 31 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.88).cgColor)
            ctx.fill(box)
            text.draw(at: CGPoint(x: box.minX + 5 / scale, y: box.midY - size.height / 2), withAttributes: attrs)
        }
        ctx.restoreGState()

        let knobPoint = knob(ruler)
        let radius = 11 / scale
        ctx.setFillColor(UIColor(red: 0x3d / 255, green: 0x6d / 255, blue: 0xf2 / 255, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: CGFloat(knobPoint.x) - radius, y: CGFloat(knobPoint.y) - radius, width: radius * 2, height: radius * 2))
        ctx.setStrokeColor(UIColor.white.cgColor)
        ctx.setLineWidth(1.6 / scale)
        ctx.addArc(
            center: CGPoint(x: CGFloat(knobPoint.x), y: CGFloat(knobPoint.y)),
            radius: radius * 0.5,
            startAngle: -.pi * 0.9,
            endAngle: .pi * 0.55,
            clockwise: false
        )
        ctx.strokePath()
    }
}
