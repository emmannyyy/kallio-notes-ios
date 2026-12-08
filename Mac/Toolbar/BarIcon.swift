import KallioEditor
import SwiftUI

/// Draws one `KallioIcon` (the 24-unit, stroke-1.8 set) in the current foreground colour.
/// The icon paths are y-down, like SwiftUI's own coordinates, so no flip is needed.
struct BarIcon: View {
    let icon: KallioIcon
    var side: CGFloat = 20

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.stroke(
                Path(icon.path(in: rect)),
                with: .foreground,
                style: StrokeStyle(
                    lineWidth: KallioIcon.lineWidth(forSide: size.width),
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            if let fill = icon.fillPath(in: rect) {
                context.fill(Path(fill), with: .foreground)
            }
        }
        .frame(width: side, height: side)
    }
}
